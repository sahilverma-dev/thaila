cask "thaila" do
  version "1.0.0-beta.3"
  sha256 "bf484e07748fb9cf2e114371e399650793c5029867cbefcfc977c806d7a1a4d7"

  url "https://github.com/sahilverma-dev/thaila/releases/download/v#{version}/Thaila-#{version}.dmg"
  name "Thaila"
  desc "Open-source floating drop shelf for macOS"
  homepage "https://github.com/sahilverma-dev/thaila"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: ">= :tahoe"

  app "Thaila.app"

  zap trash: [
    "~/Library/Application Support/Thaila",
    "~/Library/Preferences/com.sahilver.dev.thaila.plist",
  ]
end
