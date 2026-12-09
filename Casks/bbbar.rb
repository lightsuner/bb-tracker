cask "bbbar" do
  version "0.0.0"
  sha256 :no_check

  url "https://github.com/lightsuner/bb-tracker/releases/download/v#{version}/BBBar-#{version}.zip"
  name "BBBar"
  desc "Menu bar profit tracker for coffee points"
  homepage "https://github.com/lightsuner/bb-tracker"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :ventura

  app "BBBar.app"

  uninstall quit: "com.turretlabs.bbbar"

  zap trash: [
    "~/Library/Preferences/com.turretlabs.bbbar.mock.plist",
    "~/Library/Preferences/com.turretlabs.bbbar.plist",
  ]

  caveats <<~EOS
    BBBar is not notarized by Apple. If macOS blocks the first launch, open
    System Settings → Privacy & Security and click "Open Anyway" next to BBBar.
    MoMa passwords stay in the Keychain (com.turretlabs.bbbar.passwords) after uninstalling.
  EOS
end
