# Template for Casks/spacey.rb in rakshit087/homebrew-tap. scripts/release-local.sh (or the
# release workflow) fills in @VERSION@ and @SHA256@ and pushes it to the tap.
cask "spacey" do
  version "@VERSION@"
  sha256 "@SHA256@"

  url "https://github.com/rakshit087/spacey/releases/download/v#{version}/Spacey-#{version}.dmg"
  name "Spacey"
  name "Spacey: Cleaner for Mac"
  desc "Calm, careful disk cleaner that shows every file before it goes"
  homepage "https://rakshit087.github.io/spacey/"

  livecheck do
    url "https://rakshit087.github.io/spacey/appcast.xml"
    strategy :sparkle, &:short_version
  end

  auto_updates true
  depends_on macos: :sonoma

  app "Spacey.app"

  zap trash: [
    "~/.config/spacey",
    "~/Library/Application Support/com.rakshit087.spacey",
    "~/Library/Caches/com.rakshit087.spacey",
    "~/Library/HTTPStorages/com.rakshit087.spacey",
    "~/Library/Preferences/com.rakshit087.spacey.plist",
    "~/Library/Saved Application State/com.rakshit087.spacey.savedState",
    "~/Library/WebKit/com.rakshit087.spacey",
  ]
end
