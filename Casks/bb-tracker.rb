cask "bb-tracker" do
  version "1.0.0"
  sha256 "5f02d7bfa48e0bceec9b21dfd77c7cd73b7b27b3e3ca196996e37c09a324fef8"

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

  uninstall quit: "com.turretlabs.bbbar"

  zap trash: [
    "~/Library/Preferences/com.turretlabs.bbbar.mock.plist",
    "~/Library/Preferences/com.turretlabs.bbbar.plist",
  ]

  caveats <<~EOS
    BB Tracker is not notarized by Apple. If macOS blocks the first launch, open
    System Settings → Privacy & Security and click "Open Anyway" next to BB Tracker.
    Passwords stay in the Keychain (com.turretlabs.bbbar.passwords) after uninstalling.
  EOS
end
