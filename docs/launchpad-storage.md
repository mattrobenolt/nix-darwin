# launchpad storage: compressed data volume

Status: complete 2026-10-30. Seed copy, cutover, root reclaim, and phase 7
are done. The old root volume is deleted. Root is 50 GiB at gp3 baseline;
the data volume is 200 GiB at 6,000/250.

Actual result: `/nix` 69 GiB logical to 31.4 GiB on disk, `/Users/matt`
102 GiB logical to 48.1 GiB on disk, root volume down from 195 GiB used to
23 GiB. Data volume at about 78 GiB of 200 GiB after the first GC.

## Summary

Add a second EBS volume. Format it with btrfs. Move `/nix`, `/Users/matt`, and
`/tmp` onto compressed subvolumes. Keep the root volume on ext4.

The bulk copy runs while the box is online. The cutover needs a short window
for the final copy and one reboot.

## Reasons

- The root volume holds 193 GiB of 246 GiB. The Nix store is 75 GiB. Build
  artifacts under `/Users/matt` are most of the rest.
- zstd:1 compression costs less CPU than the 250 MiB/s EBS limit. Fewer bytes
  cross the network.
- A btrfs qgroup gives `/tmp` a hard cap without tmpfs.
- A separate volume keeps the growing data across instance replacement.

## Target state

| Mount | Subvolume | Options | Cap |
|---|---|---|---|
| `/nix` | `nix` | `compress=zstd:1`, `noatime` | none; GC is the policy |
| `/Users/matt` | `home` | `compress=zstd:1`, `noatime` | 150 GiB compressed |
| `/tmp` | `tmp` | `compress=zstd:1`, `noatime` | 40 GiB compressed |

- Root volume: ext4, unchanged. The OS, `/var`, Docker, and the swapfile stay
  there.
- Data volume: 200 GiB gp3, 6000 IOPS, 250 MiB/s, encrypted. Cost is about
  $36/month.
- End state: 50 GiB root plus 200 GiB data. Total provisioned capacity is 250
  GiB, the same as today. Phase 7 replaces the root volume.
- All three mounts use `neededForBoot = true`.
- `/nix` moves. GRUB already boots from `/boot/kernels`, so the move does
  not affect the boot path. See the preflight.
- `/boot` has room for the new initrd.

## Decisions for review

1. Data volume performance: 6000 IOPS and 250 MiB/s cost $20/month more than
   the 3000/125 baseline. I recommend the higher value to match the root
   volume.
2. Home cap: 150 GiB at cutover. `btrfs qgroup limit -c` is the default, so
   the limit applies after compression; compression increases the logical
   data that fits. Lower the cap to 100 GiB after the first artifact cleanup.
3. `/tmp` cap: 40 GiB compressed. Raise it online if a build needs more.
4. Replace the root volume with a 50 GiB volume after the migration (phase
   7). EBS cannot shrink, so the root stays at 250 GiB until then. Without
   phase 7, the end state costs $76/month instead of $40, and a larger root
   volume is the better deal.
5. Snapshot the root volume before the cutover. Delete the snapshot after one
   week.

## Root volume after the migration

EBS volumes can grow, not shrink. The root volume stays at 250 GiB until it
is replaced. Phase 7 replaces it with a 50 GiB volume.

After the migration, root holds only the OS, `/var`, `/boot`, and the 16 GiB
swapfile. The swapfile alone rules out a 40 GiB root. A btrfs swapfile is not
supported, so the swapfile stays on the ext4 root volume. A 50 GiB root at
gp3 baseline costs about $4/month.

Phase 7 is part of the project, not a later repair. Two 250 GiB volumes cost
$80/month. A single 500 GiB root costs $60/month. Without the root
replacement, the migration loses that comparison.

## Preflight: bootloader and /boot

GRUB already copies kernels. `install-grub.pl` enables `copyKernels` when
`/boot` and `/nix/store` are on different devices, and `/boot` is a separate
ESP. The menu entries point at `/boot/kernels`, so moving `/nix` does not
affect the bootloader. No configuration change is necessary.

Measured 2026-10-29: `/boot` is 249 MiB, 109 MiB used, 140 MiB free. One
kernel and initrd pair is 94 MiB. The cutover generation adds a new initrd
of about 25 MiB. GRUB removes obsolete files from `/boot/kernels` at each
build, and `configurationLimit = 2` bounds the entries. The ESP has room.

Add a longer menu timeout for the cutover, so a failed boot can roll back on
the serial console. The change belongs to phase 3, because it only matters at
the cutover reboot.

## Phase 0: provision and snapshot

1. Find the root volume ID and snapshot it:

   ```sh
   aws --profile playground --region us-west-2 ec2 describe-instances \
     --instance-ids "$(tofu -chdir=infra/launchpad output -raw instance_id)" \
     --query 'Reservations[0].Instances[0].BlockDeviceMappings[0].Ebs.VolumeId' \
     --output text

   aws --profile playground --region us-west-2 ec2 create-snapshot \
     --volume-id <root-volume-id> --description pre-btrfs-migration
   ```

2. Add the data volume to `infra/launchpad/instance.tf`:

   ```hcl
   resource "aws_ebs_volume" "data" {
     availability_zone = aws_instance.main.availability_zone
     size              = var.data_volume_size
     type              = "gp3"
     iops              = var.root_volume_iops
     throughput        = var.root_volume_throughput
     encrypted         = true

     tags = { Name = "${var.name}-data" }

     lifecycle { prevent_destroy = true }
   }

   resource "aws_volume_attachment" "data" {
     device_name = "/dev/sdf"
     volume_id   = aws_ebs_volume.data.id
     instance_id = aws_instance.main.id
   }
   ```

   The volume survives instance termination. `prevent_destroy` makes
   `tofu destroy` fail until someone removes that line.

3. Add `data_volume_size` to `variables.tf`. Default: 200.
4. Apply and confirm the device:

   ```sh
   tofu -chdir=infra/launchpad apply
   lsblk -o NAME,SIZE,TYPE,MOUNTPOINTS
   ```

## Phase 1: filesystem

```sh
mkfs.btrfs -L launchpad-data /dev/nvme1n1
mkdir -p /mnt/data
mount /dev/disk/by-label/launchpad-data /mnt/data

btrfs subvolume create /mnt/data/nix /mnt/data/home /mnt/data/tmp

stat -c '%a %U:%G' /Users/matt        # match the mode below
chown root:root /mnt/data/nix && chmod 0755 /mnt/data/nix
chown matt:users /mnt/data/home && chmod <mode> /mnt/data/home
chown root:root /mnt/data/tmp && chmod 1777 /mnt/data/tmp

btrfs quota enable /mnt/data
btrfs qgroup limit 150g /mnt/data/home
btrfs qgroup limit 40g /mnt/data/tmp
btrfs qgroup show -reF /mnt/data
```

Do not copy `/tmp`. It starts empty after the cutover.

## Phase 2: seed copy (online)

```sh
rsync -aHAX --numeric-ids --info=progress2 /nix/ /mnt/data/nix/
rsync -aHAX --numeric-ids --info=progress2 /Users/matt/ /mnt/data/home/
```

Do not use `--delete` on this pass. The box keeps working. Expect 30 to 60
minutes.

## Phase 3: config and boot generation

Add the mounts to the host config:

```nix
boot.loader.timeout = lib.mkForce 10; # amazon-image sets 1

fileSystems = {
  "/nix" = {
    device = "/dev/disk/by-label/launchpad-data";
    fsType = "btrfs";
    options = [ "subvol=nix" "compress=zstd:1" "noatime" ];
    neededForBoot = true;
  };
  "/Users/matt" = {
    device = "/dev/disk/by-label/launchpad-data";
    fsType = "btrfs";
    options = [ "subvol=home" "compress=zstd:1" "noatime" ];
    neededForBoot = true;
  };
  "/tmp" = {
    device = "/dev/disk/by-label/launchpad-data";
    fsType = "btrfs";
    options = [ "subvol=tmp" "compress=zstd:1" "noatime" ];
    neededForBoot = true;
  };
};
```

Add a boot oneshot for the caps:

```nix
systemd.services.launchpad-quotas = {
  description = "Apply btrfs quota limits";
  wantedBy = [ "multi-user.target" ];
  after = [ "local-fs.target" ];
  serviceConfig.Type = "oneshot";
  script = ''
    ${pkgs.btrfs-progs}/bin/btrfs qgroup limit 150g /Users/matt
    ${pkgs.btrfs-progs}/bin/btrfs qgroup limit 40g /tmp
  '';
};
```

Build the new generation before stopping the daemon:

```sh
nixos-rebuild boot --flake .#launchpad \
  --target-host root@launchpad.tail45c3.ts.net \
  --build-host root@launchpad.tail45c3.ts.net
```

`lib.mkForce` is necessary because `amazon-image.nix` defines the timeout
without `mkDefault`.

The new generation and its kernel live in the old store. Phase 4 copies them.

## Phase 4: maintenance window

1. Log agents out. Stop the Rex sessions.
2. Stop the writers:

   ```sh
   systemctl stop syncthing qmd qmd-embed.timer nix-gc.timer
   systemctl stop nix-daemon.socket nix-daemon.service
   ```

3. Final home copy:

   ```sh
   rsync -aHAX --numeric-ids --delete /Users/matt/ /mnt/data/home/
   ```

4. Final Nix copy:

   ```sh
   rsync -aHAX --numeric-ids --delete /nix/ /mnt/data/nix/
   ```

5. Reboot.

The window is 10 to 20 minutes, mostly the final copy and the boot.

## Phase 5: verify

```sh
findmnt -o TARGET,SOURCE,FSTYPE,OPTIONS /nix /Users/matt /tmp
btrfs filesystem usage /
btrfs qgroup show -reF /
compsize /nix/store
systemctl status syncthing qmd tailscaled
```

Checks:

- All three mounts are btrfs with `compress=zstd:1`.
- The qgroup limits are 150g and 40g.
- Syncthing, Tailscale, Rex, and qmd start.
- A Nix build works: `nixos-rebuild build --flake .#launchpad`.
- The compression ratio is above 1.3 after the first day.

## Phase 6: reclaim the root volume

The old data still sits on ext4 under the mounts. Remove it through a bind
mount of the root filesystem.

1. Mount the root view:

   ```sh
   mkdir -p /mnt/rootfs
   mount --bind / /mnt/rootfs
   ```

   A bind mount attaches only the one filesystem. The new subvolumes do not
   appear under `/mnt/rootfs`.

2. Verify that the old data is visible and the device differs:

   ```sh
   stat -c '%d %n' /nix /mnt/rootfs/nix
   ```

   The numbers must differ. If they match, stop and use the unmount method
   instead.

3. Delete the old contents:

   ```sh
   find /mnt/rootfs/nix -mindepth 1 -maxdepth 1 -exec rm -rf {} +
   find /mnt/rootfs/Users/matt -mindepth 1 -maxdepth 1 -exec rm -rf {} +
   find /mnt/rootfs/tmp -mindepth 1 -maxdepth 1 -exec rm -rf {} +
   ```

4. Unmount and check:

   ```sh
   umount /mnt/rootfs
   df -h /
   ```

The root volume should drop to about 30 to 40 GiB used.

## Phase 7: replace the root volume

Done 2026-10-29. The root is now 50 GiB at gp3 baseline. The data volume was
not touched, so there was no data copy and no Syncthing resync.

The method was copy and swap, not an instance replacement:

1. Create a 50 GiB gp3 volume in the same AZ.
2. Partition it exactly like the old root: ESP at sector 16384 for 509,952
   sectors, ext4 from sector 526,336 to the end. Label the ext4 `nixos`.
3. dd the 249 MiB ESP. This preserves the vfat UUID that GRUB searches for,
   and copies the bootloader, kernels, and grub.cfg.
4. Bind-mount `/` to `/mnt/oldsrc`. The bind excludes the btrfs submounts.
   Rsync the 23 GiB root view onto the new ext4.
5. Stop the instance. Detach the old root. Attach the new volume at
   `/dev/xvda`. Start.
6. Tofu refreshed to the new root with no replacement. The remaining diff was
   `delete_on_termination` and the root volume tag.

The old 250 GiB root volume was deleted on 2026-10-30 after a 15-hour soak.

## Rollback

- Before phase 6: reboot and select the previous generation in GRUB. The
  timeout is 10 seconds. The previous generation does not use the data volume.
  The old data is intact on ext4.
- After phase 6: restore the root snapshot, or re-sync `/Users/matt` from the
  Mac. The store is reproducible.

## Follow-ups

Done 2026-10-29:

- `launchpad-cache-prune.timer` runs at 22:30. It deletes `.zig-cache`
  and `zig-cache` directories, plus `target` directories that contain
  `CACHEDIR.TAG`, after 14 idle days.
- Home qgroup lowered to 100 GiB.
- `launchpad-disk-check.timer` warns hourly at 85 percent.
- `launchpad-generation-prune.timer` runs at 23:30 and keeps three
  generations. `nix.gc` alone does not delete generations.
- `min-free` 20 GiB and `max-free` 60 GiB on the store.

Remaining: none.
