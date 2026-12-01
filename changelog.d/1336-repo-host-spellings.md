### Fixed

- FC-R17 (experimental) collects a repository named by a GitHub URL however
  its host is spelled: upper case, `www.`, `http://`, a port or a trailing
  dot (#1336). A github link whose host it cannot parse leaves the rule not
  verified, never a pass.
