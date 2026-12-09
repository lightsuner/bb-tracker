cask "bb-tracker" do
  version "1.0.0"
  sha256 "af51fdb5cbccd062ec27f15c1396d275dc6ef90cf8747be0a46cf33c8b29b19d"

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
