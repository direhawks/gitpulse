# GitPulse 1.10.7

A lightweight macOS menu bar app for monitoring GitHub repositories. Supports macOS 13 or later on Apple Silicon and Intel.

## Features

- Live pull request status, checks, and estimated completion times
- GitHub Actions history, job details, and logs
- Self-hosted runner status across multiple repositories
- Configurable refresh interval and read-only mode
- GitHub sign-in with credentials stored in macOS Keychain

## Installation

1. Download the [installation package](https://github.com/direhawks/gitpulse/releases/tag/v1.10.3) and move GitPulse to Applications.
2. [Register a GitHub OAuth app](https://github.com/settings/applications/new), using this repository URL for the homepage and callback URL. Enable **Device Flow**.
3. Enter the OAuth app's public Client ID in GitPulse and sign in. Never enter a client secret or a personal access token.
4. Choose **Update** in GitPulse to install the latest version.

GitPulse is not notarized. Updates are verified against the published GitHub Actions build and compiled locally on your Mac. Install Apple's Command Line Tools if needed: `xcode-select --install`.

GitPulse requests the GitHub `repo` scope, which grants read and write access to accessible repositories, including private repositories. Read-only mode disables write actions within GitPulse.

## Development

Clone the repository and run `bash build.sh` on macOS with Apple's Command Line Tools. The app is created at `out/GitPulse.app`.

See [releases](https://github.com/direhawks/gitpulse/releases) for version history and [SECURITY.md](SECURITY.md) for security reporting.
