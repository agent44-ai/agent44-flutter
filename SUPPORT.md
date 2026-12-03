# Support and version policy

agent44's website is [agent44.ai](https://agent44.ai).

## Getting help

- **Bugs and feature requests in the SDK:** open an issue at
  [github.com/agent44-ai/agent44-flutter/issues](https://github.com/agent44-ai/agent44-flutter/issues).
  Include the SDK version, your Flutter version (`flutter --version`), the platform (iOS or
  Android) and what you expected to happen. Leave your SDK key, user ids and signatures out:
  issues are public.
- **Your account, your workspace or anything private:** email
  [support@agent44.ai](mailto:support@agent44.ai).
- **Security problems:** email [support@agent44.ai](mailto:support@agent44.ai) instead of
  opening a public issue, so it can be fixed before it's public.

## Versioning

The SDK follows [semantic versioning](https://semver.org) the way Dart packages do:

- **Before 1.0** (today): a minor release (0.3.0 → 0.4.0) may contain breaking changes; a patch
  release (0.3.0 → 0.3.1) only adds features or fixes bugs, and never breaks your code.
- **From 1.0:** breaking changes only in a major release (1.x → 2.0).

A `^0.5.0` constraint in your `pubspec.yaml` gets every non-breaking update. Every release, and
anything you need to change when upgrading, is listed in the [CHANGELOG](CHANGELOG.md).

Raising the minimum Flutter or Dart version, or the minimum iOS or Android version, counts as a
breaking change.

## How long each SDK version keeps working

Apps stay on people's phones long after you ship an update, so the agent44 API keeps working with
old SDK versions. This is the policy:

- **Every released minor version** (0.2.x, 0.3.x, …) keeps working against the agent44 API for
  **at least 12 months after the next minor version is released.** For example, if 0.4.0 comes out
  on 1 March, apps built with 0.3.x keep working until at least 1 March the following year.
- **Before an old version stops working,** it is marked deprecated in the CHANGELOG and in the
  README at least 90 days ahead, with the date it stops being supported.
- **Bug fixes and security fixes** go into the latest minor version. Update to it to get them.
- When the API adds a feature, older SDK versions keep working; they just don't offer the new
  feature.

If a security problem ever forces an exception to this policy, the CHANGELOG and README will say
what changed and why.
