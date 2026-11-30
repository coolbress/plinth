### Security

- The public write gate `floor-check` will send pull-request bodies and
  record appends through (#1293), not yet called by any write: every rule
  that matches a name, a path or a value now shares one boundary, letters,
  digits and hyphens, so Markdown emphasis no longer hides a home path or
  another repository's slug; and a value from the machine area is kept from
  two characters, so a two-character folder of a machine path is refused.
