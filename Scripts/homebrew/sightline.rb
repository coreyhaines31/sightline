cask "sightline" do
  version "0.0.0"
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"

  url "https://github.com/coreyhaines31/sightline/releases/download/v#{version}/Sightline-#{version}.dmg"
  name "Sightline"
  desc "Teleprompter that follows your voice and finds your best takes"
  homepage "https://github.com/coreyhaines31/sightline"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on macos: ">= :sonoma"

  app "Sightline.app"
  binary "#{appdir}/Sightline.app/Contents/Helpers/sightline-cli", target: "sightline"

  zap trash: [
    "~/Library/Application Support/Sightline",
    "~/Library/Preferences/com.sightlineformac.Sightline.plist",
  ]
end
