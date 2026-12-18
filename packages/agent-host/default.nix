{
  writeShellApplication,
  coreutils,
  curl,
  jq,
  openssh,
  restic,
  sops,
}:
writeShellApplication {
  name = "agent-host";
  runtimeInputs = [
    coreutils
    curl
    jq
    openssh
    restic
    sops
  ];
  text = ''
    : "''${AGENT_HOST_HOSTS:=${./hosts.json}}"
  ''
  + builtins.readFile ../../modules/nixos/agent-role/r2.sh
  + builtins.readFile ./agent-host.sh;
}
