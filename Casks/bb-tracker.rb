cask "bb-tracker" do
  version "1.2.0"
  sha256 "d7a0961c79931696df2a4a1faf2622c1fd342379f6b6161c16cba37d6235c596"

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
