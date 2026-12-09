cask "bb-tracker" do
  version "1.0.0"
  sha256 "5e63e6890a8ec89fd1f6fc60ee6b32533061509df3a78a6beaffe745131f6ac2"

  url "https://github.com/lightsuner/bb-tracker/releases/download/v#{version}/BB-Tracker-#{version}.zip"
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
