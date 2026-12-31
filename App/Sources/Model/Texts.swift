import KorobkaCore
import KorobkaEngine
import SwiftUI

// What the core's enums are called on screen.

extension ArchiveFormat {
    var title: String {
        switch self {
        case .zip: "ZIP"
        case .sevenZip: "7Z"
        case .tarGzip: "TAR.GZ"
        case .rar: "RAR"
        }
    }
}

extension CompressionLevel {
    var title: LocalizedStringKey {
        switch self {
        case .fast: "Faster"
        case .normal: "Normal"
        case .maximum: "Smaller"
        }
    }
}

extension VolumeSize {
    var title: LocalizedStringKey {
        switch self {
        case .mail: "18 MB, for email"
        case .hundredMegabytes: "100 MB"
        case .messenger: "1.9 GB, for Telegram"
        case .fat32: "4 GB, for FAT32 drives"
        }
    }
}

extension CodePage {
    var title: LocalizedStringKey {
        switch self {
        case .utf8: "Unicode (UTF-8)"
        case .dosCyrillic: "Cyrillic (Windows archivers, CP866)"
        case .windowsCyrillic: "Cyrillic (Windows-1251)"
        case .koi8r: "Cyrillic (KOI8-R)"
        case .dosUS: "Western (CP437)"
        case .dosWestern: "Western European (CP850)"
        case .dosCentralEuropean: "Central European (CP852)"
        case .shiftJIS: "Japanese (Shift JIS)"
        case .gbk: "Chinese Simplified (GBK)"
        case .korean: "Korean (CP949)"
        case .big5: "Chinese Traditional (Big5)"
        }
    }
}

extension Work {
    var title: LocalizedStringKey {
        switch (kind, phase) {
        case (.opening, _): "Opening the file…"
        case (_, .preparing): "Preparing…"
        case (_, .packing): "Creating the archive…"
        case (_, .checking): "Checking the archive…"
        case (_, .unpacking): "Unpacking…"
        }
    }
}

extension ArchiveError {
    var title: String {
        switch self {
        case .engineMissing: String(localized: "A part of Korobka is missing")
        case .passwordRequired: String(localized: "A password is needed")
        case .wrongPassword: String(localized: "Wrong password")
        case .notAnArchive: String(localized: "This is not an archive")
        case .missingVolume: String(localized: "A part of the archive is missing")
        case .damaged: String(localized: "The archive is damaged")
        case .noSpace: String(localized: "Not enough disk space")
        case .unsupportedMethod: String(localized: "This kind of archive is not supported")
        case .cannotWrite: String(localized: "Cannot write to this folder")
        case .cannotRead: String(localized: "Cannot read a file")
        case .fileChanged: String(localized: "A file changed while it was being packed")
        case .nothingToPack: String(localized: "There is nothing inside")
        case .nothingToProtect: String(localized: "There is nothing to protect with a password")
        case .notProtected: String(localized: "The password did not work")
        case .duplicateNames: String(localized: "Two files have the same name")
        case .failed: String(localized: "Something went wrong")
        }
    }

    var advice: String {
        switch self {
        case .engineMissing:
            String(
                localized:
                    "Install Korobka again. If you were creating a RAR archive, check that the rar tool is still installed."
            )
        case .passwordRequired, .wrongPassword:
            String(localized: "Check the keyboard layout and Caps Lock, then try again.")
        case .notAnArchive:
            String(
                localized:
                    "The file has an archive’s extension but something else inside. It may not have downloaded completely."
            )
        case .missingVolume(let name):
            name.map { String(localized: "Put all the parts in one folder. Not found: \($0)") }
                ?? String(localized: "Put all the parts in one folder.")
        case .damaged:
            String(localized: "It may not have downloaded completely. Try downloading it again or ask for a new copy.")
        case .noSpace:
            String(localized: "Free up some space or choose another disk.")
        case .unsupportedMethod:
            String(localized: "It uses a compression or encryption method Korobka does not know.")
        case .cannotWrite(let path):
            String(
                localized:
                    "Choose another folder or allow access in System Settings › Privacy & Security › Files and Folders. Folder: \(path)"
            )
        case .cannotRead(let path):
            String(
                localized:
                    "Allow access in System Settings › Privacy & Security › Files and Folders. File: \(path)")
        case .fileChanged(let path):
            String(localized: "Close the program that uses it and pack again. File: \(path)")
        case .nothingToPack:
            String(localized: "No files were found.")
        case .nothingToProtect:
            String(localized: "A password protects files, and there are only empty folders here.")
        case .notProtected:
            String(
                localized:
                    "The finished archive opened without its password, so Korobka deleted it. Please report this on GitHub."
            )
        case .duplicateNames(let name):
            String(
                localized:
                    "“\(name)” was added from two different folders. Rename one of them.")
        case .failed(let message):
            message
        }
    }
}
