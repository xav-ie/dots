# nox-vm identity, shared by its NixOS config (../hosts/_nox-vm-body.nix) and
# the darwin side that runs it (../darwin/nox-vm.nix).
{
  # Admin login, the same key the retired vps took.
  sshKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMW+HCZNdLZO3RVs9XCCw9iOeBprmfEfjTVsiuB81LOr";
  # Generated on nox and placed at install, so the sops recipient is known
  # before the VM first boots.
  hostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIk+jUY36nh/oL4dYCZGklXPzNHF6y+vEOxqjHO9M2X0";
  # The same, base64-encoded, as nix.buildMachines wants it.
  hostKeyBase64 = "c3NoLWVkMjU1MTkgQUFBQUMzTnphQzFsWkRJMU5URTVBQUFBSUlrK2pVWTM2bmgvb0w0ZFlDWkdrbFhQek5IRjZ5K3ZFT3hxakhPOU0yWDA=";
  # nox's nix-daemon (root) logs in with /etc/nix/builder_ed25519 to build
  # aarch64-linux here.
  builderKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIC7fs4WmHPhyyt1DxN43U70z60pd2ImwJyKLaJ0jKIgv";
  # vfkit's virtio-net NAT device; fixed so the vmnet DHCP lease stays put.
  mac = "5a:94:ef:e4:0c:ee";
  tailnetName = "nox-vm.gecko-bonito.ts.net";
}
