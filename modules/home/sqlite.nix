{
  flake.modules.homeManager.common =
    { pkgs, ... }:
    {
      home.packages = [ pkgs.sqlite-interactive ];
      home.file.".sqliterc".text = ''
        .headers on
        .mode box
        .nullvalue NULL
        .output /dev/stderr
        .print "sqlite3: .tables | .schema T | PRAGMA table_info(T);"
        .print "  real types: SELECT typeof(col), COUNT(*) FROM T GROUP BY 1;"
        .print "  one row: .mode line   tables: .mode box   quit: .quit"
        .output
      '';
    };
}
