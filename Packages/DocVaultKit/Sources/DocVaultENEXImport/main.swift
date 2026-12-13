import Foundation
import CryptoKit
import DocVaultCore
import DocVaultServices

@main struct FolderImporter {
    static func main() async {
        do {
            let args=Array(CommandLine.arguments.dropFirst())
            guard (args.count == 5 || ((args.count == 7 || (args.count == 8 && args[7] == "--audit-only")) && args[5] == "--year" && Int(args[6]) != nil)),let expected=UUID(uuidString:args[2]) else {
                print("Usage: docvault-enex-import SOURCE_FOLDER LIBRARY_FOLDER CONFIRMED_LIBRARY_UUID APP_DEVICE_STATE RUN_FOLDER");exit(1)
            }
            let source=URL(fileURLWithPath:args[0]),root=URL(fileURLWithPath:args[1]),state=URL(fileURLWithPath:args[3]),run=URL(fileURLWithPath:args[4])
            guard try LibraryStorageService.descriptor(at:root).id == expected else { throw LibraryError.staleRevision }
            let rootPath=root.resolvingSymlinksInPath().path,sourcePath=source.resolvingSymlinksInPath().path,runPath=run.resolvingSymlinksInPath().path
            guard rootPath != sourcePath,!sourcePath.hasPrefix(rootPath+"/"),!rootPath.hasPrefix(sourcePath+"/"),runPath != rootPath,!runPath.hasPrefix(rootPath+"/"),runPath != sourcePath,!runPath.hasPrefix(sourcePath+"/"),
                  FileManager.default.fileExists(atPath:state.appendingPathComponent("device.json").path) else { throw LibraryStorageError.invalid("Use the existing application device state and a separate local run folder.") }
            let files=try ENEXFolderImport.discover(source)
            let bytes=try files.reduce(Int64(0)) { $0 + Int64(try $1.url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0) }
            let free=try root.resourceValues(forKeys:[.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage ?? 0
            guard free > bytes*4+5_000_000_000 else { throw LibraryStorageError.invalid("Insufficient verified free space for archives, attachments and recovery data.") }
            let check=Process();check.executableURL=URL(fileURLWithPath:"/usr/bin/pgrep");check.arguments=["-f","/DocVault[^/]*[.]app/Contents/MacOS/DocVault"];check.standardOutput=FileHandle.nullDevice
            try check.run();check.waitUntilExit();guard check.terminationStatus == 1 else { throw LibraryStorageError.invalid("Quit DocVault normally before running this utility.") }
            let store=try await LocalLibraryStore.openProduction(at:root,localState:state)
            do {
                try await ENEXFolderImport.run(sourceRoot:source,store:store,ledgerURL:run.appendingPathComponent("ledger.json"),year:args.count >= 7 ? Int(args[6]) : nil,auditOnly:args.contains("--audit-only"),cancelled:{!args.contains("--audit-only") && FileManager.default.fileExists(atPath:run.appendingPathComponent("STOP").path)},progress:{ print($0);fflush(nil) })
                await store.close()
            } catch { await store.close();throw error }
        } catch { let e=error as NSError;print("Stopped safely: \(error.localizedDescription) [\(e.domain):\(e.code)]. Retained plans/checkpoints are not deleted.");exit(1) }
    }
}
