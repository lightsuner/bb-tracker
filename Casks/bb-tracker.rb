cask "bb-tracker" do
  version "1.4.0"
  sha256 "80229cbeb919eab8844a185492999855ebd74a81dd8409f9db1e7015ef322927"

  url "https://github.com/lightsuner/bb-tracker/releases/download/v#{version}/BB-Tracker-#{version}.dmg"
  name "BB Tracker"
  desc "Menu bar tracker of coffee point revenue and your profit share"
  homepage "https://github.com/lightsuner/bb-tracker"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :ventura

  app "BB Tracker.app"

  uninstall quit:   "com.turretlabs.bbtracker",
            signal: [["TERM", "com.turretlabs.bbtracker"]]

  zap trash: [
    "~/Library/Preferences/com.turretlabs.bbtracker.mock.plist",
    "~/Library/Preferences/com.turretlabs.bbtracker.plist",
  ]

  caveats <<~EOS
    BB Tracker is not notarized by Apple. If macOS blocks the first launch, open
    System Settings → Privacy & Security and click "Open Anyway" next to BB Tracker.
    Passwords stay in the Keychain (com.turretlabs.bbtracker.passwords) after uninstalling.
  EOS
end
