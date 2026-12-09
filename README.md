<div align="center">

<img src="docs/images/icon.png" width="128" alt="BB Tracker icon">

# BB Tracker

**Your coffee points' profit, right in the menu bar.**

A tiny Mac and iPhone app for people who own a share in coffee points.<br>
It reads the card sales of your points and shows what you have earned this month, always one glance away.

[![Latest release](https://img.shields.io/github/v/release/lightsuner/bb-tracker?label=download&color=8bc78f)](https://github.com/lightsuner/bb-tracker/releases/latest)
![macOS 13+](https://img.shields.io/badge/macOS-13%2B-lightgrey)
![iOS 17+](https://img.shields.io/badge/iOS-17%2B-lightgrey)
![Apple Silicon and Intel](https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-lightgrey)

**English** · [Русский](README.ru.md)

</div>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/window-en-dark.png">
  <img src="docs/images/window-en-light.png" alt="BB Tracker window with three coffee points and the total profit for the month">
</picture>

## Why BB Tracker

Owning a share in a coffee point usually means opening a dashboard, adding up card sales, subtracting the threshold and multiplying by your share, every time you are curious. BB Tracker does that for you every five minutes and keeps the answer in the menu bar:

- **One number that matters.** Your profit for the month across all points, in pastel green when you are in plus and pastel red when you are not.
- **Every point at a glance.** A compact card per point: revenue against the threshold, today's sales and cups, machines that went silent.
- **The whole picture when you want it.** Today, yesterday, this and last week, this and last month: revenue, cups and average sale. Plus last month by the formula, to check against the actual payout.
- **Honest math.** `(card revenue for the month − threshold) × point coefficient × your %`. Each point has its own threshold, coefficient and share, and the app explains how to work them out.

<img src="docs/images/menu-en.png" width="420" align="right" alt="BB Tracker menu bar panel">

### Made to stay out of the way

- Lives in the menu bar; appears in the Dock only while its window is open.
- Starts at login, pauses while your Mac sleeps.
- English and Russian, following your system language. You can switch it in Settings.
- Revenue in other currencies (for example Czech koruna) is converted to euros at the daily ECB rate.
- Native, about 2 MB, no third-party code.

### Private by design

- Your passwords stay in the macOS Keychain on your Mac.
- The app talks only to the sales service of your points (and to the ECB for exchange rates). No accounts, no servers of ours, no analytics.
- If the service rejects a password, BB Tracker stops trying until you press Refresh, so your account never gets locked by repeated attempts.

<br clear="right">

## Install

### Homebrew

```bash
brew tap lightsuner/bb-tracker https://github.com/lightsuner/bb-tracker
brew install --cask lightsuner/bb-tracker/bb-tracker
```

The full name tells Homebrew to trust this one cask from the tap. Update later with `brew upgrade --cask bb-tracker`.

### Download

Get `BB-Tracker-<version>.zip` from the [latest release](https://github.com/lightsuner/bb-tracker/releases/latest), unzip it and drag **BB Tracker** to **Applications**.

### First launch

BB Tracker is not notarized by Apple yet, so macOS blocks the first launch. Open **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to BB Tracker. You do this once after installing or updating.

## Getting started

1. Click the cup in the menu bar, then the gear to open **Settings**.
2. Click **Add point** and enter the login and password you use to see the point's sales.
3. Set the **threshold**, the **coefficient** and **your %**. The **How to calculate?** link next to the fields explains where to find the numbers.

The point is saved after the login is accepted. Add as many points as you have.

## iPhone

The same numbers on your phone: total profit, a card per point and the details of each point, in light and dark mode. Home Screen widgets in two sizes show your profit for the month and refresh on their own about every 30 minutes.

The iPhone app is not in the App Store yet: you install it from source with Xcode and a free Apple ID. See [docs/development.md](docs/development.md#iphone).

<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/iphone-en-dark.png">
  <img src="docs/images/iphone-en-light.png" width="320" alt="BB Tracker on iPhone">
</picture>
&nbsp;&nbsp;
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/iphone-widgets-en-dark.png">
  <img src="docs/images/iphone-widgets-en-light.png" width="320" alt="BB Tracker widgets on the Home Screen">
</picture>
</p>

## FAQ

**Where do the numbers come from?**
From the same online account where you see the card sales and machine status of your points. Cash is not included.

**macOS asks for Keychain access after an update. Is that normal?**
Yes. BB Tracker is signed without an Apple Developer ID, so macOS asks once for every new version. Click **Always Allow**.

**I don't see the cup in the menu bar.**
macOS hides menu bar icons when there is not enough room, for example next to an app with a long menu. Switch to Finder or free up some space.

**Does BB Tracker change anything in my account?**
No. It only reads data.

## For developers

How to build, test and release: [docs/development.md](docs/development.md).
