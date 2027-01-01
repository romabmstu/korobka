cask "korobka" do
  version "0.1.1"
  sha256 "f0f320a725de0b9011cbc88ef78a5e7d81984c3528d0b58546b699c92b859ada"

  url "https://github.com/romabmstu/korobka/releases/download/v#{version}/Korobka.dmg"
  name "Korobka"
  desc "Archiver that keeps file names readable on Windows"
  homepage "https://romabmstu.github.io/korobka/"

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
