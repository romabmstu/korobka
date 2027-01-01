cask "korobka" do
  version :latest
  sha256 :no_check

  url "https://github.com/romabmstu/korobka/releases/latest/download/Korobka.dmg"
  name "Korobka"
  desc "Archiver that keeps file names readable on Windows"
  homepage "https://romabmstu.github.io/korobka/"

  auto_updates true
  depends_on macos: ">= :sonoma"

  app "Korobka.app"

  # Not notarized, so Gatekeeper would block the first launch.
  postflight do
    system_command "/usr/bin/xattr",
                   args: ["-dr", "com.apple.quarantine", "#{appdir}/Korobka.app"]
  end

  uninstall quit: "io.github.romabmstu.Korobka"

  zap trash: [
    "~/Library/Application Support/io.github.romabmstu.Korobka",
    "~/Library/Preferences/io.github.romabmstu.Korobka.plist",
  ]
end
