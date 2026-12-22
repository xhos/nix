{inputs, ...}: {
  flake.modules.nixos.reboot-averne = {
    config,
    pkgs,
    ...
  }: let
    path = "/run/current-system/sw/bin/reboot-averne";

    reboot-averne = pkgs.writeShellApplication {
      name = "reboot-averne";
      runtimeInputs = with pkgs; [config.nix.package coreutils efibootmgr gnugrep gnused libnotify nixos-install systemd util-linux];
      text = ''
        [[ $EUID -eq 0 ]] || exec /run/wrappers/bin/sudo ${path}

        flake=${inputs.self}
        root=/dev/disk/by-partlabel/disk-averne-root
        esp=$(realpath -e /dev/disk/by-partlabel/disk-averne-ESP)
        uuid=$(lsblk -dno PARTUUID "$esp")
        mnt=/run/averne
        stamp=$mnt/persist/var/lib/averne-flake

        as_user() {
          runuser -u xhos -- env HOME=/home/xhos DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u xhos)/bus" "$@"
        }

        notify() {
          echo "$1"
          as_user notify-send -a averne averne "$1" || true
        }

        entry() {
          efibootmgr -v | grep -iF "$uuid" | sed -n 's/^Boot\([0-9A-Fa-f]\{4\}\)\*\? averne.*/\1/p' || true
        }

        unmount() {
          if mountpoint -q "$mnt"; then umount -R "$mnt"; fi
        }

        update() {
          local sys
          mkdir -p "$mnt" || return 1
          mount -t tmpfs -o mode=755 averne "$mnt" || return 1
          mount --mkdir -t btrfs -o subvol=nix,compress=zstd,noatime "$root" "$mnt/nix" || return 1
          mount --mkdir -t btrfs -o subvol=persist,compress=zstd,noatime "$root" "$mnt/persist" || return 1
          mount --mkdir -o umask=0077 "$esp" "$mnt/boot" || return 1

          if [[ -f $stamp && $(<"$stamp") == "$flake" ]]; then return 0; fi

          notify "Updating to match vyverne, will reboot when done"
          sys=$(as_user nix build --no-link --print-out-paths "path:$flake#nixosConfigurations.averne.config.system.build.toplevel") || return 1
          nixos-install --root "$mnt" --system "$sys" --no-root-passwd --no-channel-copy || return 1
          mkdir -p "$mnt/persist/var/lib" || return 1
          echo "$flake" >"$stamp" || return 1
        }

        if [[ -z $(entry) ]]; then
          efibootmgr --quiet --create-only \
            --disk "/dev/$(lsblk -dno PKNAME "$esp")" --part "$(lsblk -dno PARTN "$esp")" \
            --label averne --loader '\EFI\systemd\systemd-bootx64.efi'
        fi

        unmount
        trap unmount EXIT
        if ! update; then
          notify "Update failed, booting averne as it was"
          sleep 5
        fi
        unmount

        efibootmgr --quiet --bootnext "$(entry)"
        systemctl reboot
      '';
    };
  in {
    environment.systemPackages = [
      reboot-averne
      (pkgs.makeDesktopItem {
        name = "reboot-averne";
        desktopName = "Reboot into averne";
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
