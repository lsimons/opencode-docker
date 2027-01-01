# Security policy

## Project status

opencode-docker is an early experiment with no releases, and it is not
implemented yet (see [docs/strategy.md](docs/strategy.md)). Do not rely
on it as a security boundary. It is maintained on a best-effort basis:
there is no bounty, no support and no guaranteed response time.

## Supported versions

Only `main`. There are no releases and no backports.

## Reporting a vulnerability

**Report privately, not as a public issue.** Use GitHub private
vulnerability reporting:

> **[Report a vulnerability](https://github.com/lsimons/opencode-docker/security/advisories/new)**

That opens a draft advisory visible only to you and the maintainers. If
you cannot use it, open a public issue containing *only* a request for a
private channel, with no details.

Please include the commit you tested, the `ocd` flags in use, the
container runtime and host OS, and a description of the weakness and its
impact. Describe the *class* of problem rather than attaching a working
exploit, and never include real credentials, tokens, or session
transcripts.

## Scope

In scope: the `ocd` launcher, the images it builds, the proxy sidecar,
and every control the security requirements claim
([SEC00-index](docs/requirements/SEC00-index.md)). Examples: the agent
container reaching a host outside the allowlist, reaching the Docker
host or a metadata address, seeing the model key or another host
credential, or writing to a path the launcher later acts on.

A finding that a documented control does not hold as documented is in
scope and welcome. Risks the threat model
([T00-index](docs/threats/T00-index.md)) accepts are not defects: for
example, data the agent sends to a host that is on the allowlist.

Vulnerabilities in OpenCode, Docker, Rancher Desktop, Caddy or Squid
belong upstream with those projects.
