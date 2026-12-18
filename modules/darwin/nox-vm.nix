# nox-vm: the NixOS VM that can take over the agent role
# (../hosts/nox-vm.nix), run by vfkit on Apple's Virtualization framework
# (QEMU with HVF is killed on this Mac). It is also nox's aarch64-linux builder.
# The disk and EFI variables live in ~/.local/state/nox-vm; the installed
# system boots through vfkit's EFI firmware. The agent waits for disk.img, so
# nothing runs before the install.
_: {
  flake.modules.darwin.macos =
    { config, pkgs, ... }:
    let
      vm = import ../_lib/nox-vm.nix;
      state = "/Users/${config.defaultUser}/.local/state/nox-vm";
      run = pkgs.writeShellScript "nox-vm" ''
        vars="efi,variable-store=${state}/efi-vars"
        [ -e ${state}/efi-vars ] || vars="$vars,create"
        exec ${pkgs.vfkit}/bin/vfkit \
          --cpus 4 \
          --memory 6144 \
          --bootloader "$vars" \
          --device virtio-blk,path=${state}/disk.img \
          --device virtio-net,nat,mac=${vm.mac} \
          --device virtio-rng \
          --device virtio-serial,logFilePath=${state}/console.log \
          --pidfile ${state}/vfkit.pid
      '';
    in
    {
      launchd.user.agents.nox-vm.serviceConfig = {
        ProgramArguments = [ "${run}" ];
        # Runs while the disk exists, and comes back if the guest powers off.
        KeepAlive.PathState."${state}/disk.img" = true;
        ThrottleInterval = 30;
        ProcessType = "Interactive";
        StandardOutPath = "${state}/vfkit.log";
        StandardErrorPath = "${state}/vfkit.log";
      };

      nix.buildMachines = [
        {
          hostName = vm.tailnetName;
          system = "aarch64-linux";
          maxJobs = 4;
          speedFactor = 2;
          supportedFeatures = [
            "nixos-test"
            "benchmark"
            "big-parallel"
          ];
          protocol = "ssh-ng";
          sshUser = config.defaultUser;
          # Root-only key left by the removed linux-builder; nix-daemon runs
          # as root and has no other key the VM trusts.
          sshKey = "/etc/nix/builder_ed25519";
          publicHostKey = vm.hostKeyBase64;
        }
      ];

      home-manager.users.${config.defaultUser}.programs.ssh.settings.nox-vm = {
        HostKeyAlias = "nox-vm";
        HostName = vm.tailnetName;
      };
    };
}
