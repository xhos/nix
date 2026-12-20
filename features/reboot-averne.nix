{
  flake.modules.nixos.reboot-averne = {pkgs, ...}: let
    path = "/run/current-system/sw/bin/reboot-averne";

    reboot-averne = pkgs.writeShellApplication {
      name = "reboot-averne";
      runtimeInputs = with pkgs; [coreutils efibootmgr gnugrep gnused rsync systemd util-linux];
      text = ''
        [[ $EUID -eq 0 ]] || exec /run/wrappers/bin/sudo ${path}

        esp=$(realpath -e /dev/disk/by-partlabel/disk-averne-ESP)
        uuid=$(lsblk -dno PARTUUID "$esp")

        entry() {
          efibootmgr -v | grep -iF "$uuid" | sed -n 's/^Boot\([0-9A-Fa-f]\{4\}\)\*\? averne.*/\1/p' || true
        }

        if [[ -z $(entry) ]]; then
          efibootmgr --quiet --create-only \
            --disk "/dev/$(lsblk -dno PKNAME "$esp")" --part "$(lsblk -dno PARTN "$esp")" \
            --label averne --loader '\EFI\systemd\systemd-bootx64.efi'
        fi

        mnt=$(mktemp -d)
        if mount -t btrfs -o subvol=persist /dev/disk/by-partlabel/disk-averne-root "$mnt"; then
          mkdir -p "$mnt/var/lib/bluetooth"
          rsync -a /var/lib/bluetooth/ "$mnt/var/lib/bluetooth/" || echo "bluetooth sync failed" >&2
          umount "$mnt"
        fi
        rmdir "$mnt"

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
