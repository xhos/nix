{
  flake.modules.nixos.reboot-windows = {pkgs, ...}: let
    path = "/run/current-system/sw/bin/reboot-windows";

    reboot-windows = pkgs.writeShellApplication {
      name = "reboot-windows";
      runtimeInputs = with pkgs; [coreutils efibootmgr gnugrep gnused hivex libnotify systemd util-linux];
      text = ''
        [[ $EUID -eq 0 ]] || exec /run/wrappers/bin/sudo ${path}

        esp=99f578e7-60be-469e-8efc-fb4f925ec140
        root=/dev/disk/by-partuuid/46661a1a-36df-47ee-8e30-dc0fc185b443
        mnt=/run/windows
        tmp=$(mktemp -d)

        notify() {
          echo "$1"
          runuser -u xhos -- env DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u xhos)/bus" \
            notify-send -a windows Windows "$1" || true
        }

        cleanup() {
          if mountpoint -q "$mnt"; then umount "$mnt"; fi
          rm -rf "$tmp"
        }
        trap cleanup EXIT

        sync_bluetooth() {
          local hive=$mnt/Windows/System32/config/SYSTEM
          local prefix='HKEY_LOCAL_MACHINE\SYSTEM'
          local set keys info adapter device key

          mkdir -p "$mnt" || return 1
          mount -t ntfs3 "$root" "$mnt" || return 1
          cp "$hive" "$tmp/SYSTEM" || return 1
          # unequal sequence numbers: the hive has changes that are only in its log
          cmp -s <(od -An -tx1 -j4 -N4 "$tmp/SYSTEM") <(od -An -tx1 -j8 -N4 "$tmp/SYSTEM") || return 1

          set=$(printf 'ControlSet%03d' "$(hivexget "$tmp/SYSTEM" '\Select' Current)") || return 1
          keys="$set\\Services\\BTHPORT\\Parameters\\Keys"
          hivexregedit --export --prefix "$prefix" "$tmp/SYSTEM" "$keys" >"$tmp/old.reg" || return 1

          printf 'Windows Registry Editor Version 5.00\n' >"$tmp/new.reg"
          for info in /var/lib/bluetooth/*/*/info; do
            key=$(sed -n '/^\[LinkKey\]/,/^\[/s/^Key=//p' "$info")
            device=$(basename "$(dirname "$info")" | tr -d : | tr '[:upper:]' '[:lower:]')
            adapter=$(basename "$(dirname "$(dirname "$info")")" | tr -d : | tr '[:upper:]' '[:lower:]')
            [[ -n $key ]] || continue
            sed -n "/\\\\$adapter\]/I,/^\$/p" "$tmp/old.reg" | grep -qi "^\"$device\"=" || continue
            printf '\n[%s\\%s\\%s]\n"%s"=hex:%s\n' "$prefix" "$keys" "$adapter" "$device" \
              "$(sed 's/../&,/g; s/,$//' <<<"$key")" >>"$tmp/new.reg"
          done

          hivexregedit --merge --prefix "$prefix" "$tmp/SYSTEM" "$tmp/new.reg" || return 1
          cp "$hive" "$hive.nixos-bak" || return 1
          cp "$tmp/SYSTEM" "$hive" || return 1
          umount "$mnt"
        }

        entry() {
          efibootmgr -v | grep -iF "$esp" | sed -n 's/^Boot\([0-9A-Fa-f]\{4\}\).*/\1/p' | head -n1
        }

        if ! sync_bluetooth; then
          notify "Bluetooth sync failed, rebooting without it"
          sleep 5
        fi

        efibootmgr --quiet --bootnext "$(entry)"
        systemctl reboot
      '';
    };
  in {
    environment.systemPackages = [
      reboot-windows
      (pkgs.makeDesktopItem {
        name = "reboot-windows";
        desktopName = "Reboot into Windows";
        exec = path;
        icon = "system-reboot";
      })
    ];

    security.sudo.extraRules = [
      {
        users = ["xhos"];
        commands = [
          {
            command = path;
            options = ["NOPASSWD"];
          }
        ];
      }
    ];
  };
}
