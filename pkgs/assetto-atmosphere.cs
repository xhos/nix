using System;
using System.Collections.Generic;
using System.Globalization;
using AssettoServer.Commands;
using AssettoServer.Commands.Attributes;
using AssettoServer.Network.Tcp;
using AssettoServer.Server;
using AssettoServer.Server.Configuration;
using AssettoServer.Server.Plugin;
using AssettoServer.Server.Weather;
using AssettoServer.Server.Weather.Implementation;
using AssettoServer.Shared.Weather;
using Autofac;
using Microsoft.AspNetCore.Mvc;
using NodaTime;
using Qmmands;

namespace AtmospherePlugin;

public class AtmosphereModule : AssettoServerModule
{
    protected override void Load(ContainerBuilder builder)
    {
        builder.RegisterType<Snow>().AsSelf().SingleInstance();
        builder.RegisterType<Atmosphere>().AsSelf().As<IWeatherImplementation>().SingleInstance();
    }
}

public record struct Air(float Rain, float Wetness, float Puddles, float Ambient, float Road, float Wind, float Direction, float Humidity)
{
    public static Air Of(WeatherData w) => new(w.RainIntensity, w.RainWetness, w.RainWater, w.TemperatureAmbient,
        w.TemperatureRoad, w.WindSpeed, w.WindDirection, w.Humidity);

    public static Air Mix(Air a, Air b, float t)
    {
        float turn = (b.Direction - a.Direction + 540) % 360 - 180;
        return new Air(Lerp(a.Rain, b.Rain, t), Lerp(a.Wetness, b.Wetness, t), Lerp(a.Puddles, b.Puddles, t),
            Lerp(a.Ambient, b.Ambient, t), Lerp(a.Road, b.Road, t), Lerp(a.Wind, b.Wind, t),
            (a.Direction + turn * t + 360) % 360, Lerp(a.Humidity, b.Humidity, t));
    }

    public static float Lerp(float a, float b, float t) => a + (b - a) * t;
}

public record struct Sky(WeatherFxType From, WeatherFxType To, float Mix);

// how much snow lies on the ground, 0 to 1
public class Snow
{
    private const float Melting = 2;
    private long _last;

    public float Amount { get; private set; }

    public void Update(WeatherData w)
    {
        long now = Environment.TickCount64;
        float minutes = (now - _last) / 60000f;
        bool started = _last != 0;
        _last = now;
        // it was cold before the server started too
        if (!started) Amount = w.TemperatureAmbient < Melting ? 1 : 0;
        else Amount = Math.Clamp(Amount + minutes * PerMinute(w.TemperatureAmbient, w.RainIntensity), 0, 1);
    }

    private static float PerMinute(float air, float falling)
    {
        if (air >= Melting) return -0.02f * (air - Melting) - 0.1f * falling;
        return falling > 0 ? 0.03f + 0.35f * falling : 0;
    }
}

[ApiController]
public class SnowController(Snow snow) : ControllerBase
{
    [HttpGet("/snow")]
    public string Get() => snow.Amount.ToString("0.000", CultureInfo.InvariantCulture);
}

// holds every value the server would otherwise recalculate each second
public class Atmosphere : IWeatherImplementation
{
    private readonly WeatherFxV1Implementation _sender;
    private readonly IWeatherTypeProvider _types;
    private readonly Snow _snow;
    private readonly object _lock = new();

    private WeatherData? _held;
    private Sky _sky;
    private Air _from, _to;
    private List<(Sky From, Sky To)> _legs = [];
    private long _began;
    private float _seconds;

    public Atmosphere(EntryCarManager cars, CSPFeatureManager features, IWeatherTypeProvider types, Snow snow)
    {
        _sender = new WeatherFxV1Implementation(cars, features);
        _types = types;
        _snow = snow;
    }

    public void Hold(WeatherData now, Sky sky, Air air, float seconds)
    {
        lock (_lock)
        {
            if (!IsHeld(now))
                _sky = new Sky(now.Type.WeatherFxType, now.UpcomingType.WeatherFxType, now.TransitionValue / (float)ushort.MaxValue);
            _held = now;
            _from = Air.Of(now);
            _to = air;
            _legs = Path(_sky, sky);
            _began = Environment.TickCount64;
            _seconds = seconds;
            Apply(now);
        }
    }

    public void SendWeather(WeatherData weather, ZonedDateTime dateTime, ACTcpClient? client = null)
    {
        lock (_lock)
        {
            if (IsHeld(weather)) Apply(weather);
            else _held = null;
            _snow.Update(weather);
        }
        _sender.SendWeather(weather, dateTime, client);
    }

    // chat commands replace the weather or its type, and then win
    private bool IsHeld(WeatherData w) => ReferenceEquals(w, _held)
        && w.Type.WeatherFxType == _sky.From && w.UpcomingType.WeatherFxType == _sky.To;

    // only two skies can be blended at once, so others are reached through the nearest one
    private static List<(Sky, Sky)> Path(Sky now, Sky next)
    {
        if (now.From == next.From && now.To == next.To) return [(now, next)];
        bool first = now.Mix < 0.5f;
        var at = first ? now.From : now.To;
        List<(Sky, Sky)> legs = [];
        if (now.From != now.To && now.Mix is > 0 and < 1) legs.Add((now, now with { Mix = first ? 0 : 1 }));
        if (at != next.From) legs.Add((new Sky(at, next.From, 0), new Sky(at, next.From, 1)));
        legs.Add((next with { Mix = 0 }, next));
        return legs;
    }

    private void Apply(WeatherData w)
    {
        float t = _seconds <= 0 ? 1 : Math.Clamp((Environment.TickCount64 - _began) / 1000f / _seconds, 0, 1);
        float at = t * _legs.Count;
        int leg = Math.Min((int)at, _legs.Count - 1);
        var (a, b) = _legs[leg];
        _sky = b with { Mix = Air.Lerp(a.Mix, b.Mix, at - leg) };
        if (_sky.From == _sky.To) _sky.Mix = 0;

        w.Type = _types.GetWeatherType(_sky.From);
        w.UpcomingType = _types.GetWeatherType(_sky.To);
        w.TransitionValue = (ushort)(_sky.Mix * ushort.MaxValue);
        w.TransitionValueInternal = 0;
        w.TransitionDuration = double.PositiveInfinity;

        var air = Air.Mix(_from, _to, t);
        w.RainIntensity = air.Rain;
        w.RainWetness = air.Wetness;
        w.RainWater = air.Puddles;
        w.TemperatureAmbient = air.Ambient;
        w.TemperatureRoad = air.Road;
        w.WindSpeed = air.Wind;
        w.WindDirection = (int)air.Direction;
        w.Humidity = air.Humidity;
    }
}

[RequireAdmin]
public class AtmosphereCommands(Atmosphere atmosphere, WeatherManager weather, ACServerConfiguration configuration) : ACModuleBase
{
    [Command("atmosphere")]
    public void Set(float seconds, string sky, string blend, float mix, float rain, float wetness, float puddles,
        float ambient, float road, float wind, float direction, float humidity, float timeSpeed)
    {
        if (!Enum.TryParse(sky, true, out WeatherFxType from) || !Enum.TryParse(blend, true, out WeatherFxType to))
        {
            Reply("Unknown sky.");
            return;
        }
        configuration.Server.TimeOfDayMultiplier = timeSpeed;
        atmosphere.Hold(weather.CurrentWeather, new Sky(from, to, mix),
            new Air(rain, wetness, puddles, ambient, road, wind, direction, humidity), seconds);
        weather.SendWeather();
        Reply("Atmosphere has been set.");
    }
}
