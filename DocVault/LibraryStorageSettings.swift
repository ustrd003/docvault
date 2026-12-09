import SwiftUI
import AppKit
import DocVaultCore
import DocVaultServices

private func selectStorageFolder(message:String,action: @escaping @MainActor (URL) async -> Void) {
    let panel = NSOpenPanel(); panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.canCreateDirectories = true; panel.message = message
    guard panel.runModal() == .OK, let url = panel.url else { return }
    Task { let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }; await action(url) }
}
struct LibraryStorageSettings: View {
    @ObservedObject var model:LibraryViewModel
    @State private var name = "DocVault Library"
    @State private var kind = LibraryStorageKind.privateProduction
    @State private var transfer = false
    @State private var conflictID = ""
    @State private var recoveryPlan: MetadataConflictRecoveryPlan?
    @State private var confirmRecovery = false
    var body: some View {
        Section("Active library") {
            Text(model.libraryLabel).font(.headline)
            Text(model.rootPath).font(.caption).textSelection(.enabled)
            Button("Open Production Library…") {
                selectStorageFolder(message:"Select the DocVault library folder in iCloud Drive, including a shared folder you can access.") { url in do { try await model.useProductionLibrary(url) } catch { model.storageMessage = error.localizedDescription } }
            }.disabled(model.demonstration || model.storageBusy || model.busy)
            Button("Open Local Test Library") { Task { await model.useLocalTestLibrary() } }.disabled(model.demonstration || model.storageBusy || model.busy)
            Button(model.isOpen ? "Reload Synchronized Changes" : "Retry Selected Library") { Task { if model.isOpen { await model.reloadProductionLibrary() } else { await model.open() } } }.disabled(model.storageBusy || model.busy)
            Button("Show Library in Finder") { model.revealLibrary() }.disabled(!model.isOpen)
            Text("Downloaded documents remain local. Waiting cloud items and conflicts are reported; conflicting revisions are never silently overwritten. Close editors before explicitly reloading revisions for writing.").font(.caption)
        }
        Section("Metadata conflict recovery") {
            TextField("Affected document UUID",text:$conflictID)
            Button("Review Ancestor Conflict…") {
                Task {
                    do {
                        guard let id = UUID(uuidString:conflictID.trimmingCharacters(in:.whitespacesAndNewlines)) else { throw LibraryStorageError.invalid("Enter the complete document UUID from the warning or diagnostic.") }
                        recoveryPlan = try await model.reviewMetadataConflict(id); confirmRecovery = true
                    } catch { model.storageMessage = error.localizedDescription }
                }
            }.disabled(!model.libraryKind.isProduction || model.busy || model.storageBusy)
            Button("Copy Legacy Inbox to Local Staging") {
                if let id = UUID(uuidString:conflictID.trimmingCharacters(in:.whitespacesAndNewlines)) { Task { await model.copyLegacyInboxToLocal(id) } }
                else { model.storageMessage = "Enter the complete legacy document UUID first." }
            }.disabled(!model.libraryKind.isProduction || model.busy || model.storageBusy)
            Text("Copying preserves the cloud source and its conflict status. Unproven competing versions are refused.").font(.caption)
            Text("Read-only review refuses competing or unproven revisions. Resolution requires confirmation and retains every version and draft.").font(.caption)
        }.confirmationDialog("Resolve only verified older ancestor versions?",isPresented:$confirmRecovery,titleVisibility:.visible) {
            Button("Preserve Versions and Resolve Ancestors") { if let recoveryPlan { Task { await model.resolveMetadataAncestors(recoveryPlan) } } }
            Button("Cancel",role:.cancel) { recoveryPlan = nil }
        } message: { Text("Document: \(recoveryPlan?.documentID.uuidString ?? ""). \(recoveryPlan?.conflictSHA256.count ?? 0) older versions will be marked resolved after revalidation and verified private copies. Current metadata is not replaced; original revisions remain. This changes iCloud conflict status and may publish interrupted-job recovery. No AI runs.") }
        Section("Create a separate production library") {
            TextField("New folder name",text:$name)
            Picker("Library type",selection:$kind) { Text("Private").tag(LibraryStorageKind.privateProduction); Text("Shared").tag(LibraryStorageKind.sharedProduction) }
            Text("Choose an unshared iCloud folder for private data. Share a separate folder in Finder for shared access with authorized Apple IDs. These labels do not grant or remove filesystem permissions.").font(.caption)
            Button("Create in Chosen Folder…") {
                selectStorageFolder(message:"Choose the parent iCloud Drive folder. A new, empty named DocVault folder will be created; existing content is never adopted.") { parent in
                    do { let value = try NotebookCatalog.validatedName(name); await model.createProductionLibrary(at:parent.appendingPathComponent(value),kind:kind) } catch { model.storageMessage = error.localizedDescription }
                }
            }.disabled(model.demonstration || model.storageBusy || model.busy || name.isEmpty)
            Button("Copy Current Test Library into New Production Folder…") { transfer = true }.disabled(model.libraryKind != .test || model.demonstration || !model.isOpen || model.storageBusy)
            Text("Transfer is a verified copy of the whole current test library into a NEW production folder, not a merge. Originals, IDs, drafts and history are retained. No transfer occurs merely by creating or opening a production library.").font(.caption)
        }
        if model.storageBusy { ProgressView() }
        if let message = model.storageMessage { Text(message).font(.callout).textSelection(.enabled) }
        Text("Search indexes and monitored-folder access bookmarks are private to this Mac and stay outside production iCloud storage.").font(.caption)
        EmptyView().confirmationDialog("Copy all \(model.documents.count) test-library records into a new production library?",isPresented:$transfer) {
            Button("Choose New Destination") {
                selectStorageFolder(message:"Choose a parent outside the source library. A new production copy is created; nothing in the source is moved or deleted.") { parent in
                    do { let value = try NotebookCatalog.validatedName(name); await model.transferTestLibrary(to:parent.appendingPathComponent(value),kind:kind) } catch { model.storageMessage = error.localizedDescription }
                }
            }
            Button("Cancel",role:.cancel) {}
        } message: { Text("Source: \(model.rootPath). This includes retained/cancelled records and portable metadata. Existing production libraries cannot be overwritten or merged by this action.") }
    }
}
struct LibraryBackupSettings: View {
    @ObservedObject var model:LibraryViewModel
    @State private var destination = "Not selected"
    @State private var restoreKind = LibraryStorageKind.privateProduction
    private var key:String { "storage.backup.bookmark."+(model.libraryID?.uuidString ?? "none") }
    var body: some View {
        Section("Independent versioned backup") {
            Text("Source: \(model.libraryLabel)").font(.headline)
            Text(model.rootPath).font(.caption).textSelection(.enabled)
            Text("Choose a local folder or mounted Synology NAS folder outside iCloud and this library. Each successful backup is a new verified version; incomplete copies are never labeled complete.").font(.caption)
            Text("Destination: \(destination)").font(.caption).textSelection(.enabled)
            Button("Choose Backup Destination…") {
                selectStorageFolder(message:"Choose an independent local or mounted NAS folder, not a cloud-synchronized folder.") { url in
                    do { WorkspacePreferences.store.set(try url.bookmarkData(options:.withSecurityScope,includingResourceValuesForKeys:nil,relativeTo:nil),forKey:key); destination = url.path }
                    catch { model.backupMessage = error.localizedDescription }
                }
            }.disabled(model.storageBusy)
            Button("Create Verified Versioned Backup") {
                do { let url = try backupDestination(); Task { let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }; await model.createBackup(in:url) } }
                catch { model.backupMessage = error.localizedDescription }
            }.disabled(!model.isOpen || model.storageBusy || destination == "Not selected")
            Button("Verify Backup Folder…") { selectStorageFolder(message:"Choose one completed DocVault-Backup version folder.") { await model.verifyBackup($0) } }.disabled(model.storageBusy)
        }
        Section("Restore into a separate library") {
            Picker("Restored library",selection:$restoreKind) { Text("Private").tag(LibraryStorageKind.privateProduction); Text("Shared").tag(LibraryStorageKind.sharedProduction) }
            Text("Choose the backup version, then a parent for a new restored library. The active library is never overwritten or automatically switched.").font(.caption)
            Button("Restore Verified Backup…") {
                selectStorageFolder(message:"Choose the completed backup version to restore.") { backup in
                    let panel = NSOpenPanel(); panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.canCreateDirectories = true
                    panel.message = "Choose a parent for a NEW restored library. Existing libraries are never overwritten."
                    guard panel.runModal() == .OK, let parent = panel.url else { return }
                    let access = parent.startAccessingSecurityScopedResource(); defer { if access { parent.stopAccessingSecurityScopedResource() } }
                    await model.restoreBackup(backup,to:parent.appendingPathComponent("DocVault-Restored-\(UUID().uuidString.prefix(8))"),kind:restoreKind)
                }
            }.disabled(model.storageBusy)
        }
        if model.storageBusy { ProgressView() }
        Text(model.backupMessage).font(.callout).textSelection(.enabled)
        Text("Backup includes portable library originals, attachments, metadata, provenance and note/revision history. Device-local search caches, scanner bookmarks and personal AI configuration are not portable library authority. No scheduling, NAS API or remote service is used.").font(.caption)
        EmptyView().task(id:model.libraryID) { if let url = try? backupDestination() { destination = url.path } else { destination = "Not selected" } }
    }
    private func backupDestination() throws -> URL {
        guard let data = WorkspacePreferences.store.data(forKey:key) else { throw LibraryStorageError.invalid("Select a backup destination first.") }
        var stale = false
        let url = try URL(resolvingBookmarkData:data,options:[.withSecurityScope,.withoutUI],relativeTo:nil,bookmarkDataIsStale:&stale)
        return url
    }
}
