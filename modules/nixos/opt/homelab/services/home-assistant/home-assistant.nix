{
  pkgs,
  config,
  lib,
  ...
}: {
  options.homelab.home-assistant.enable = lib.mkEnableOption "enable home assistant";

  config = lib.mkIf config.homelab.home-assistant.enable {
    sops.secrets."ssh/vyverne" = {
      mode = "0600";
      owner = "hass";
    };

    homelab.exposedServices.home-assistant = {
      port = 8123;
      name = "home assistant";
      dashboard.group = "home";
    };

    # mdns for homekit discovery
    homelab.firewall.extraInputRules = ''
      iifname ${config.homelab.baremetal.interface} ip saddr 10.0.0.0/24 udp dport 5353 accept
    '';

    services.home-assistant = let
      yandexBase = "yandex_station_xk0000000000000286720000e2296918";
      yandexStationId = "media_player.${yandexBase}";
      thermostat = "climate.thermostat";
      wakeTemp = 23;

      strips = [
        {
          id = "living_room_shelf";
          name = "Shelf";
        }
        {
          id = "bedroom";
          name = "Bedroom";
        }
        {
          id = "kitchen_bar";
          name = "Bar";
        }
      ];

      tile = entity: extra:
        {
          type = "tile";
          inherit entity;
        }
        // extra;
      feature = type: {inherit type;};
      wide = {grid_options.columns = "full";};
      section = heading: icon: cards: {
        type = "grid";
        cards =
          [
            {
              type = "heading";
              inherit heading icon;
            }
          ]
          ++ cards;
      };
      sections = title: path: icon: sections: {
        inherit title path icon sections;
        type = "sections";
        max_columns = 3;
      };
      graph = entity: name: color:
        tile entity (wide
          // {
            inherit name color;
            features = [
              {
                type = "trend-graph";
                hours_to_show = 24;
              }
            ];
          });
      slider = entity: name:
        tile entity (wide
          // {
            inherit name;
            features = [
              {
                type = "numeric-input";
                style = "slider";
              }
            ];
            features_position = "inline";
          });
      dropdown = entity: name:
        tile entity (wide
          // {
            inherit name;
            features = [(feature "select-options")];
            features_position = "inline";
          });
      dimmer = {
        id,
        name,
      }:
        tile "light.${id}" (wide
          // {
            inherit name;
            icon = "mdi:led-strip-variant";
            tap_action.action = "toggle";
            icon_tap_action.action = "toggle";
            features = [(feature "light-brightness")];
            features_position = "inline";
          });
      station =
        {
          type = "media-control";
          entity = yandexStationId;
        }
        // wide;
    in {
      enable = true;
      extraComponents = [
        "wled"
        "rest"
        "upnp"
        "met"
        "homekit_controller"
        "google_translate"
        "mcp_server"
        "ollama"
        "wyoming"
        "ecobee"
      ];
      customComponents = [
        # 3.22.3 fixes login, yandex.ru/quasar was retired
        (pkgs.home-assistant-custom-components.yandex-station.overridePythonAttrs (old: rec {
          version = "3.22.3";
          src = pkgs.fetchFromGitHub {
            owner = "AlexxIT";
            repo = "YandexStation";
            tag = "v${version}";
            hash = "sha256-xQRgklLCE18GdMFBNDJjxoiqitBedCbAHhP/v7zD2DM=";
          };
          doCheck = false;
        }))
      ];
      lovelaceConfig = {
        title = "Home";
        views = [
          ((sections "Home" "home" "mdi:home" [
              (section "Lights" "mdi:lightbulb-group" (map dimmer strips
                ++ [
                  (tile "light.all_lights" {
                    name = "All lights";
                    tap_action.action = "toggle";
                  })
                  (tile "switch.wled_album_sync" {
                    name = "Album sync";
                    tap_action.action = "toggle";
                  })
                ]))
              (section "Climate" "mdi:thermostat" [
                (tile thermostat (wide
                  // {
                    name = "Thermostat";
                    features = [(feature "target-temperature") (feature "climate-hvac-modes")];
                  }))
                (graph "sensor.thermostat_current_temperature" "Temperature" "orange")
                (tile "sensor.thermostat_current_humidity" {name = "Humidity";})
                (tile "sensor.wake_time" {name = "Wake up";})
              ])
              (section "Media" "mdi:speaker" [
                station
                (tile "switch.pc_power" (wide
                  // {
                    name = "PC";
                    icon = "mdi:desktop-tower";
                    features = [(feature "toggle")];
                    features_position = "inline";
                  }))
              ])
              (section "Weather" "mdi:weather-partly-cloudy" [
                ({
                    type = "weather-forecast";
                    entity = "weather.forecast_home";
                    forecast_type = "daily";
                  }
                  // wide)
              ])
            ])
            // {
              badges = [
                {
                  type = "entity";
                  entity = "person.mark";
                }
                {
                  type = "entity";
                  entity = "sensor.pixel_9_pro_battery_level";
                }
                {
                  type = "entity";
                  entity = "sensor.pixel_9_pro_next_alarm";
                  icon = "mdi:alarm";
                }
              ];
            })
          (sections "Lights" "lights" "mdi:led-strip-variant" (map (strip:
            section strip.name "mdi:led-strip-variant" [
              (tile "light.${strip.id}" (wide
                // {
                  inherit (strip) name;
                  tap_action.action = "toggle";
                  features = [(feature "light-brightness") (feature "light-color") (feature "light-color-favorites")];
                }))
              (dropdown "select.${strip.id}_preset" "Preset")
              (dropdown "select.${strip.id}_color_palette" "Palette")
              (slider "number.${strip.id}_speed" "Speed")
              (slider "number.${strip.id}_intensity" "Intensity")
              (tile "switch.${strip.id}_nightlight" {name = "Nightlight";})
              (tile "switch.${strip.id}_reverse" {name = "Reverse";})
              (tile "switch.${strip.id}_sync_send" {name = "Sync send";})
              (tile "switch.${strip.id}_sync_receive" {name = "Sync receive";})
              (dropdown "select.${strip.id}_live_override" "LedFx override")
            ])
          strips))
          (sections "Climate" "climate" "mdi:thermostat" [
            (section "Thermostat" "mdi:thermostat" [
              ({
                  type = "thermostat";
                  entity = thermostat;
                  features = [(feature "climate-hvac-modes")];
                }
                // wide)
              (tile "button.thermostat_clear_hold" (wide // {name = "Clear hold";}))
            ])
            (section "Last 24 hours" "mdi:chart-line" [
              (graph "sensor.thermostat_current_temperature" "Temperature" "orange")
              (graph "sensor.thermostat_current_humidity" "Humidity" "blue")
            ])
            (section "Morning" "mdi:weather-sunset-up" [
              (tile "sensor.wake_time" {name = "Wake up";})
              (tile "sensor.wake_preheat_start" {name = "Preheat";})
            ])
          ])
          (sections "Phone" "phone" "mdi:cellphone" [
            (section "Location" "mdi:map-marker" [
              ({
                  type = "map";
                  hours_to_show = 24;
                  entities = ["person.mark"];
                }
                // wide)
              (tile "sensor.pixel_9_pro_geocoded_location" (wide // {name = "Address";}))
            ])
            (section "Phone" "mdi:cellphone" [
              (graph "sensor.pixel_9_pro_battery_level" "Battery" "green")
              (tile "sensor.pixel_9_pro_battery_state" {name = "Charging";})
              (tile "sensor.pixel_9_pro_remaining_charge_time" {name = "Time to full";})
              (tile "sensor.pixel_9_pro_battery_temperature" {name = "Battery temp";})
              (tile "sensor.pixel_9_pro_battery_health" {name = "Battery health";})
              (tile "sensor.pixel_9_pro_wi_fi_connection" {name = "Wi-Fi";})
              (tile "sensor.pixel_9_pro_network_type" {name = "Network";})
              (tile "sensor.pixel_9_pro_ringer_mode" {name = "Ringer";})
              (tile "sensor.pixel_9_pro_next_alarm" {name = "Next alarm";})
            ])
            (section "Health" "mdi:heart-pulse" [
              (graph "sensor.pixel_9_pro_heart_rate" "Heart rate" "red")
              (tile "sensor.pixel_9_pro_daily_steps" {name = "Steps";})
              (tile "sensor.pixel_9_pro_daily_distance" {name = "Distance";})
              (tile "sensor.pixel_9_pro_sleep_duration" {name = "Sleep";})
              (tile "sensor.pixel_9_pro_resting_heart_rate" {name = "Resting HR";})
              (tile "sensor.pixel_9_pro_active_calories_burned" (wide // {name = "Active calories";}))
            ])
          ])
          (sections "System" "system" "mdi:server" ([
              (section "Backups" "mdi:backup-restore" [
                (tile "sensor.backup_backup_manager_state" (wide // {name = "Status";}))
                (tile "sensor.backup_last_successful_automatic_backup" {name = "Last backup";})
                (tile "sensor.backup_next_scheduled_automatic_backup" {name = "Next backup";})
              ])
            ]
            ++ map (strip:
              section strip.name "mdi:led-strip-variant" [
                (tile "update.${strip.id}_firmware" (wide // {name = "Firmware";}))
                (tile "sensor.${strip.id}_estimated_current" {name = "Current";})
                (tile "sensor.${strip.id}_ip" {name = "IP";})
                (tile "button.${strip.id}_restart" (wide // {name = "Restart";}))
              ])
            strips))
          {
            title = "All";
            path = "all";
            icon = "mdi:format-list-bulleted";
            strategy.type = "original-states";
          }
        ];
      };

      config = {
        default_config = {};

        lovelace.dashboards.nixos-lovelace = {
          mode = "yaml";
          filename = "ui-lovelace.yaml";
          title = "Home";
          icon = "mdi:home-assistant";
          show_in_sidebar = true;
        };
        wake_on_lan = {};
        logger.logs."custom_components.yandex_station" = "debug";

        yandex_station = {
          devices = {
            "xk0000000000000286720000e2296918" = {
              host = "10.0.0.130";
              name = "Yandex Station Max";
            };
          };
        };

        shell_command = {
          shutdown_vyverne = "${pkgs.openssh}/bin/ssh -i ${
            config.sops.secrets."ssh/vyverne".path
          } -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -p 22 xhos@10.0.0.11 sudo shutdown -h now";
        };

        light = [
          {
            platform = "group";
            name = "All lights";
            unique_id = "all_lights";
            entities = map (strip: "light.${strip.id}") strips;
          }
        ];

        switch = [
          {
            platform = "rest";
            name = "WLED Album Sync";
            resource = "http://127.0.0.1:9123/state";
            state_resource = "http://127.0.0.1:9123/status";
            body_on = builtins.toJSON {enabled = true;};
            body_off = builtins.toJSON {enabled = false;};
            headers.Content-Type = "application/json";
            is_on_template = "{{ value_json.enabled }}";
            icon = "mdi:album";
          }
          {
            platform = "wake_on_lan";
            mac = "3c:8c:f8:61:df:78";
            broadcast_address = "10.0.0.255";
            name = "PC Power";
            host = "10.0.0.11";
            turn_off = {
              service = "shell_command.shutdown_vyverne";
            };
          }
        ];

        template = [
          {
            device_tracker = [
              (let
                tracker = attr: ''
                  {% set at_home = is_state('sensor.pixel_9_pro_wi_fi_connection', 'aer') %}
                  {{ state_attr('zone.home' if at_home else 'device_tracker.pixel_9_pro', '${attr}') }}
                '';
              in {
                name = "Pixel presence";
                unique_id = "pixel_presence";
                latitude = tracker "latitude";
                longitude = tracker "longitude";
              })
            ];
          }
          {
            sensor = [
              {
                # phone alarm if it's between 3am and noon on the upcoming morning, else 7:30am
                name = "Wake time";
                device_class = "timestamp";
                state = ''
                  {% set fallback = today_at('07:30') + timedelta(days=0 if now().hour < 12 else 1) %}
                  {% set a = states('sensor.pixel_9_pro_next_alarm') | as_datetime(none) %}
                  {% set a = a | as_local if a is not none else none %}
                  {% if a is not none and a.date() == fallback.date() and 3 <= a.hour < 12 %}
                    {{ a.isoformat() }}
                  {% else %}
                    {{ fallback.isoformat() }}
                  {% endif %}
                '';
              }
              {
                # ~20 min per °C to reach wakeTemp, from thermostat history
                name = "Wake preheat start";
                device_class = "timestamp";
                availability = "{{ states('sensor.wake_time') | as_datetime(none) is not none }}";
                state = ''
                  {% set cur = states('sensor.thermostat_current_temperature') | float(19) %}
                  {% set mins = ([${toString wakeTemp} - cur, 0] | max) * 20 + 10 %}
                  {{ (states('sensor.wake_time') | as_datetime - timedelta(minutes=mins)).isoformat() }}
                '';
              }
            ];
          }
        ];

        automation = [
          {
            alias = "Thermostat - Wake preheat";
            trigger = [
              {
                platform = "time";
                at = "sensor.wake_preheat_start";
              }
            ];
            action = [
              {variables.wake = "{{ states('sensor.wake_time') }}";}
              {
                service = "climate.set_temperature";
                target.entity_id = thermostat;
                data = {
                  hvac_mode = "heat";
                  temperature = wakeTemp;
                };
              }
              {wait_template = "{{ now() >= (wake | as_datetime) + timedelta(hours=1) }}";}
              {
                service = "climate.set_temperature";
                target.entity_id = thermostat;
                data = {
                  hvac_mode = "heat_cool";
                  # thermostat enforces a 3°C heat/cool gap
                  target_temp_low = 19;
                  target_temp_high = 22;
                };
              }
            ];
            mode = "single";
          }
          {
            alias = "Thermostat - Evening";
            trigger = [
              {
                platform = "time";
                at = "21:00:00";
              }
            ];
            action = [
              {
                service = "climate.set_temperature";
                target.entity_id = thermostat;
                data = {
                  hvac_mode = "heat_cool";
                  target_temp_low = 17;
                  target_temp_high = 20;
                };
              }
            ];
            mode = "single";
          }
          {
            alias = "Yandex - Turn On Computer";
            trigger = [
              {
                platform = "event";
                event_type = "yandex_speaker";
                event_data = {
                  value = "ничего не делай";
                  entity_id = yandexStationId;
                };
              }
            ];
            action = [
              {
                service = "switch.turn_on";
                target.entity_id = "switch.pc_power";
              }
              {
                service = "media_player.play_media";
                target.entity_id = yandexStationId;
                data = {
                  media_content_type = "text";
                  media_content_id = "Включаю компьютер";
                };
              }
            ];
            mode = "single";
          }
          {
            alias = "Yandex - Turn Off Computer";
            trigger = [
              {
                platform = "event";
                event_type = "yandex_speaker";
                event_data = {
                  value = "ничего не делай!";
                  entity_id = yandexStationId;
                };
              }
            ];
            action = [
              {
                service = "switch.turn_off";
                target.entity_id = "switch.pc_power";
              }
              {
                service = "media_player.play_media";
                target.entity_id = yandexStationId;
                data = {
                  media_content_type = "text";
                  media_content_id = "Выключаю компьютер";
                };
              }
            ];
            mode = "single";
          }
          {
            alias = "Yandex - Toggle WLED";
            trigger = [
              {
                platform = "event";
                event_type = "yandex_speaker";
                event_data = {
                  value = "ничего не делай!!";
                  entity_id = yandexStationId;
                };
              }
            ];
            action = [
              {
                service = "light.toggle";
                target.entity_id = "light.all_lights";
              }
            ];
            mode = "single";
          }
          {
            alias = "Yandex - Toggle WLED Sync";
            trigger = [
              {
                platform = "event";
                event_type = "yandex_speaker";
                event_data = {
                  value = "ничего не делай!!!!";
                  entity_id = yandexStationId;
                };
              }
            ];
            action = [
              {
                service = "switch.toggle";
                target.entity_id = "switch.wled_album_sync";
              }
              {
                service = "media_player.play_media";
                target.entity_id = yandexStationId;
                data = {
                  media_content_type = "text";
                  media_content_id = "переключаю синхронизацию";
                };
              }
            ];
            mode = "single";
          }
          # {
          #   alias = "Yandex - Auto Sync Shopping List";
          #   trigger = [
          #     {
          #       platform = "time";
          #       at = ["15:00:00"];
          #     }
          #   ];
          #   action = [
          #     {
          #       variables = {
          #         volume = "{{ state_attr('${yandexStationId}', 'volume_level') }}";
          #       };
          #     }
          #     {
          #       service = "media_player.volume_set";
          #       target.entity_id = yandexStationId;
          #       data = {
          #         volume_level = 0;
          #       };
          #     }
          #     {
          #       service = "media_player.play_media";
          #       target.entity_id = yandexStationId;
          #       data = {
          #         media_content_id = "update";
          #         media_content_type = "shopping_list";
          #       };
          #     }
          #     {
          #       wait_for_trigger = [
          #         {
          #           platform = "state";
          #           entity_id = yandexStationId;
          #           attribute = "alice_state";
          #           to = "IDLE";
          #         }
          #       ];
          #       timeout = "00:01:00";
          #       continue_on_timeout = true;
          #     }
          #     {
          #       service = "media_player.volume_set";
          #       target.entity_id = yandexStationId;
          #       data = {
          #         volume_level = "{{ volume }}";
          #       };
          #     }
          #   ];
          #   mode = "single";
          # }
          {
            alias = "Yandex - Manual Sync Shopping List";
            trigger = [
              {
                platform = "event";
                event_type = "yandex_speaker";
                event_data = {
                  value = "ничего не делай!!!";
                  entity_id = yandexStationId;
                };
              }
            ];
            action = [
              {
                service = "media_player.play_media";
                target.entity_id = yandexStationId;
                data = {
                  media_content_id = "update";
                  media_content_type = "shopping_list";
                };
              }
            ];
            mode = "single";
          }
        ];
      };
    };
  };
}
