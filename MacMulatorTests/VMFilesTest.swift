//
//  VMFilesTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

class VMFilesTest: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("VMFilesTest-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testUEFIOfArmVMsHasFirmwareAndVariables() throws {
        let vm = makeVM(architecture: QemuConstants.ARCH_ARM64)

        QemuUtils.populateUEFIConfig(virtualMachine: vm)
        QemuUtils.populateUEFIConfig(virtualMachine: vm)

        XCTAssertEqual([QemuConstants.MEDIATYPE_EFI, QemuConstants.MEDIATYPE_EFI_VARS], vm.drives.map(\.mediaType))
        XCTAssertEqual(try resource("EFI_ARM.fd"), FileManager.default.contents(atPath: vm.path + "/efi-0.fd"))
        XCTAssertEqual(try resource("EFI_VARS_ARM.fd"), FileManager.default.contents(atPath: vm.path + "/efi-vars-0.fd"))
        XCTAssertEqual(2, VirtualMachine.readFromPlist(vm.path, MacMulatorConstants.INFO_PLIST)?.drives.count)
    }

    func testUEFIOfIntelVMsHasNoSeparateVariables() throws {
        let vm = makeVM(architecture: QemuConstants.ARCH_X64)

        QemuUtils.populateUEFIConfig(virtualMachine: vm)

        XCTAssertEqual([QemuConstants.MEDIATYPE_EFI], vm.drives.map(\.mediaType))
        XCTAssertEqual(try resource("EFI_x64.fd"), FileManager.default.contents(atPath: vm.path + "/efi-0.fd"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vm.path + "/efi-vars-0.fd"))
    }

    func testUEFIKeepsTheSavedVariables() throws {
        let vm = makeVM(architecture: QemuConstants.ARCH_ARM64)
        let savedVariables = Data("boot order".utf8)
        try savedVariables.write(to: URL(fileURLWithPath: vm.path + "/efi-vars-0.fd"))

        QemuUtils.populateUEFIConfig(virtualMachine: vm)

        XCTAssertEqual(savedVariables, FileManager.default.contents(atPath: vm.path + "/efi-vars-0.fd"))
    }

    func testBIOSLeavesNoFirmwareInTheVM() throws {
        for architecture in [QemuConstants.ARCH_X64, QemuConstants.ARCH_ARM64] {
            let vm = makeVM(architecture: architecture)
            vm.addVirtualDrive(VirtualDrive(path: vm.path + "/disk-0.qvd", name: "disk-0", format: QemuConstants.FORMAT_QCOW2, mediaType: QemuConstants.MEDIATYPE_DISK, size: 10))
            for bootMode in [QemuConstants.BOOT_UEFI, QemuConstants.BOOT_UEFI_SECURE, QemuConstants.BOOT_BIOS] {
                vm.bootMode = bootMode
                try QemuUtils.updateFirmware(of: vm)
            }

            XCTAssertEqual(["disk-0"], vm.drives.map(\.name), architecture)
            XCTAssertEqual([], try firmwareFiles(of: vm), architecture)
            XCTAssertEqual(["disk-0"], VirtualMachine.readFromPlist(vm.path, MacMulatorConstants.INFO_PLIST)?.drives.map(\.name), architecture)
        }
    }

    func testEachUEFIModeKeepsItsOwnVariablesOnIntel() throws {
        let vm = makeVM(architecture: QemuConstants.ARCH_X64)
        let secureTemplate = try resource("SECURE_EFI_x64.fd")
        let length = try XCTUnwrap(UTMQemuConfiguration.variableStoreLength(secureTemplate))
        let secureURL = URL(fileURLWithPath: vm.path + "/efi-secure-0.fd")
        vm.bootMode = QemuConstants.BOOT_UEFI_SECURE
        try QemuUtils.updateFirmware(of: vm)
        // The variables change, and the code is of an older version
        var used = secureTemplate
        used[length - 1] ^= 0xFF
        used[length] ^= 0xFF
        try used.write(to: secureURL)

        try QemuUtils.updateFirmware(of: vm)
        XCTAssertEqual(used, try Data(contentsOf: secureURL), "without a change of mode the firmware stays")

        vm.bootMode = QemuConstants.BOOT_UEFI
        try QemuUtils.updateFirmware(of: vm)
        XCTAssertEqual(["efi-0.fd", "efi-secure-vars-0.fd"], try firmwareFiles(of: vm))
        XCTAssertEqual([QemuConstants.MEDIATYPE_EFI], vm.drives.map(\.mediaType))
        XCTAssertEqual(try resource("EFI_x64.fd"), FileManager.default.contents(atPath: vm.path + "/efi-0.fd"), "the variables of the other mode are not used")

        vm.bootMode = QemuConstants.BOOT_UEFI_SECURE
        try QemuUtils.updateFirmware(of: vm)
        XCTAssertEqual(["efi-secure-0.fd", "efi-vars-0.fd"], try firmwareFiles(of: vm))
        XCTAssertEqual([QemuConstants.MEDIATYPE_EFI_SECURE], vm.drives.map(\.mediaType))
        let restored = try Data(contentsOf: secureURL)
        XCTAssertEqual(used.prefix(length), restored.prefix(length))
        XCTAssertEqual(secureTemplate.suffix(from: length), restored.suffix(from: length))
    }

    func testVariablesOfAnotherSizeAreNotUsed() throws {
        let vm = makeVM(architecture: QemuConstants.ARCH_X64)
        try Data("variables".utf8).write(to: URL(fileURLWithPath: vm.path + "/efi-vars-0.fd"))

        try QemuUtils.updateFirmware(of: vm)

        XCTAssertEqual(try resource("EFI_x64.fd"), FileManager.default.contents(atPath: vm.path + "/efi-0.fd"))
        XCTAssertEqual(["efi-0.fd"], try firmwareFiles(of: vm))
    }

    func testFirmwareIsKeptWhenItsVariablesCannotBeSetAside() throws {
        let vm = makeVM(architecture: QemuConstants.ARCH_X64)
        try QemuUtils.updateFirmware(of: vm)
        // A folder in the place of the file makes the write fail
        try FileManager.default.createDirectory(atPath: vm.path + "/efi-vars-0.fd/folder", withIntermediateDirectories: true)

        vm.bootMode = QemuConstants.BOOT_UEFI_SECURE
        XCTAssertThrowsError(try QemuUtils.updateFirmware(of: vm))

        XCTAssertEqual(try resource("EFI_x64.fd"), FileManager.default.contents(atPath: vm.path + "/efi-0.fd"))
        XCTAssertEqual([QemuConstants.MEDIATYPE_EFI], vm.drives.map(\.mediaType))
    }

    func testFirmwareIsKeptWhenItsVariablesAreNotRecognized() throws {
        let vm = makeVM(architecture: QemuConstants.ARCH_X64)
        try QemuUtils.updateFirmware(of: vm)
        let firmware = Data(repeating: 0xFF, count: 0x1000)
        try firmware.write(to: URL(fileURLWithPath: vm.path + "/efi-0.fd"))

        vm.bootMode = QemuConstants.BOOT_UEFI_SECURE
        XCTAssertThrowsError(try QemuUtils.updateFirmware(of: vm)) { error in
            XCTAssertEqual(.fileReadCorruptFile, (error as? CocoaError)?.code)
        }

        XCTAssertEqual(["efi-0.fd"], try firmwareFiles(of: vm))
        XCTAssertEqual(firmware, FileManager.default.contents(atPath: vm.path + "/efi-0.fd"))
        XCTAssertEqual([QemuConstants.MEDIATYPE_EFI], vm.drives.map(\.mediaType))

        vm.bootMode = QemuConstants.BOOT_BIOS
        try QemuUtils.updateFirmware(of: vm)
        XCTAssertEqual([], try firmwareFiles(of: vm), "BIOS keeps no variables, so it does not need to read them")
    }

    func testEachUEFIModeKeepsItsOwnVariablesOnARM() throws {
        let vm = makeVM(architecture: QemuConstants.ARCH_ARM64)
        let secureVariables = Data("secure variables".utf8)
        vm.bootMode = QemuConstants.BOOT_UEFI_SECURE
        try QemuUtils.updateFirmware(of: vm)
        try secureVariables.write(to: URL(fileURLWithPath: vm.path + "/efi-secure-vars-0.fd"))

        vm.bootMode = QemuConstants.BOOT_UEFI
        try QemuUtils.updateFirmware(of: vm)
        XCTAssertEqual(["efi-0.fd", "efi-secure-vars-0.fd", "efi-vars-0.fd"], try firmwareFiles(of: vm))
        XCTAssertEqual([QemuConstants.MEDIATYPE_EFI, QemuConstants.MEDIATYPE_EFI_VARS], vm.drives.map(\.mediaType))
        XCTAssertEqual(try resource("EFI_VARS_ARM.fd"), FileManager.default.contents(atPath: vm.path + "/efi-vars-0.fd"))

        vm.bootMode = QemuConstants.BOOT_UEFI_SECURE
        try QemuUtils.updateFirmware(of: vm)
        XCTAssertEqual(["efi-secure-0.fd", "efi-secure-vars-0.fd", "efi-vars-0.fd"], try firmwareFiles(of: vm))
        XCTAssertEqual([QemuConstants.MEDIATYPE_EFI_SECURE, QemuConstants.MEDIATYPE_EFI_SECURE_VARS], vm.drives.map(\.mediaType))
        XCTAssertEqual(secureVariables, FileManager.default.contents(atPath: vm.path + "/efi-secure-vars-0.fd"))
    }

    func testFirmwareOfVMsWithACustomCommandIsNotRemoved() throws {
        for architecture in [QemuConstants.ARCH_X64, QemuConstants.ARCH_ARM64] {
            let vm = makeVM(architecture: architecture)
            try QemuUtils.updateFirmware(of: vm)
            let files = try firmwareFiles(of: vm)
            let drives = vm.drives.map(\.name)
            vm.qemuCommand = "qemu-system-" + architecture

            vm.bootMode = QemuConstants.BOOT_BIOS
            try QemuUtils.updateFirmware(of: vm)

            XCTAssertEqual(files, try firmwareFiles(of: vm), architecture)
            XCTAssertEqual(drives, vm.drives.map(\.name), architecture)
        }
    }

    func testUEFIVMsGetTheLogosOfThisEdition() throws {
        // The test targets have no compilation condition for the edition: it is the one of the app that runs the tests
        let isAppStore = try XCTUnwrap(Bundle.main.bundleIdentifier).hasSuffix(".appstore")
        let resources = isAppStore ? ["Logo.bmp", "LogoSecure.bmp"] : ["LogoEE.bmp", "LogoEESecure.bmp"]
        for architecture in [QemuConstants.ARCH_X64, QemuConstants.ARCH_ARM64] {
            let vm = makeVM(architecture: architecture)
            let paths = [vm.path + "/uefi-logo.bmp", vm.path + "/uefi-logo-secure.bmp"]
            for bootMode in [QemuConstants.BOOT_UEFI, QemuConstants.BOOT_UEFI_SECURE] {
                vm.bootMode = bootMode
                // Like the logo of the other edition
                try Data("other logo".utf8).write(to: URL(fileURLWithPath: paths[0]))
                try QemuUtils.updateFirmware(of: vm)

                for (path, name) in zip(paths, resources) {
                    XCTAssertEqual(try resource(name), FileManager.default.contents(atPath: path), name)
                }
                XCTAssertEqual(["opt/org.macmulator/logo", "opt/org.macmulator/logo-secure"], QemuUtils.firmwareLogos(of: vm).map(\.name))
                XCTAssertEqual(paths, QemuUtils.firmwareLogos(of: vm).map(\.path))
            }

            vm.bootMode = QemuConstants.BOOT_BIOS
            XCTAssertTrue(QemuUtils.firmwareLogos(of: vm).isEmpty)
            try QemuUtils.updateFirmware(of: vm)
            XCTAssertEqual([], paths.filter(FileManager.default.fileExists(atPath:)), architecture)
        }
    }

    func testVMsWithoutALogoStartAnyway() throws {
        let vm = makeVM(architecture: QemuConstants.ARCH_ARM64)
        // A folder in the place of the VM file makes the write fail, and Qemu must not get a missing or unreadable logo
        try FileManager.default.createDirectory(atPath: vm.path + "/uefi-logo.bmp/folder", withIntermediateDirectories: true)

        XCTAssertNoThrow(try QemuUtils.updateFirmware(of: vm))

        XCTAssertEqual(["opt/org.macmulator/logo-secure"], QemuUtils.firmwareLogos(of: vm).map(\.name))
    }

    func testCustomCommandsKeepOnlyTheLogosTheyHave() throws {
        let vm = makeVM(architecture: QemuConstants.ARCH_X64)
        vm.qemuCommand = "qemu-system-x86_64"
        try QemuUtils.updateFirmware(of: vm)
        XCTAssertFalse(FileManager.default.fileExists(atPath: vm.path + "/uefi-logo.bmp"))

        vm.qemuCommand = nil
        try QemuUtils.updateFirmware(of: vm)
        vm.qemuCommand = "qemu-system-x86_64"
        vm.bootMode = QemuConstants.BOOT_BIOS
        try QemuUtils.updateFirmware(of: vm)
        XCTAssertTrue(FileManager.default.fileExists(atPath: vm.path + "/uefi-logo.bmp"))
    }

    func testARMVariablesHaveNoBootEntries() throws {
        // With the entries of another VM, the firmware puts the disk after the EFI shell, which starts instead of the guest
        for template in ["EFI_VARS_ARM.fd", "SECURE_EFI_VARS_ARM.fd"] {
            let variables = try UTMQemuConfiguration.globalVariables(XCTUnwrap(resource(template)))
            XCTAssertEqual([], variables.keys.filter { $0 == "BootOrder" || $0.range(of: "^Boot[0-9A-F]{4}$", options: .regularExpression) != nil }, template)
        }
        XCTAssertNotNil(try UTMQemuConfiguration.globalVariables(XCTUnwrap(resource("SECURE_EFI_VARS_ARM.fd")))["PK"], "the Secure Boot keys stay")
    }

    func testSecureBootUEFI() throws {
        let vm = makeVM(architecture: QemuConstants.ARCH_ARM64)

        QemuUtils.populateUEFISecureConfig(virtualMachine: vm)
        QemuUtils.populateUEFISecureConfig(virtualMachine: vm)

        XCTAssertEqual([QemuConstants.MEDIATYPE_EFI_SECURE, QemuConstants.MEDIATYPE_EFI_SECURE_VARS], vm.drives.map(\.mediaType))
        XCTAssertEqual(try resource("SECURE_EFI_ARM.fd"), FileManager.default.contents(atPath: vm.path + "/efi-secure-0.fd"))
        XCTAssertEqual(try resource("SECURE_EFI_VARS_ARM.fd"), FileManager.default.contents(atPath: vm.path + "/efi-secure-vars-0.fd"))
    }

    func testSecureBootUEFIOfIntelVMs() throws {
        let vm = makeVM(architecture: QemuConstants.ARCH_X64)

        QemuUtils.populateUEFISecureConfig(virtualMachine: vm)

        XCTAssertEqual([QemuConstants.MEDIATYPE_EFI_SECURE], vm.drives.map(\.mediaType))
        XCTAssertEqual(try resource("SECURE_EFI_x64.fd"), FileManager.default.contents(atPath: vm.path + "/efi-secure-0.fd"))
    }

    func testWindows11GetsATPMAndTheDriversDisc() throws {
        let vm = makeVM(os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_WINDOWS_11, architecture: QemuConstants.ARCH_X64)

        QemuUtils.createAuxiliaryDriveFilesOnDisk(vm)

        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: vm.path + "/tpm", isDirectory: &isDirectory) && isDirectory.boolValue)
        XCTAssertEqual([QemuConstants.MEDIATYPE_USB_CDROM], vm.drives.map(\.mediaType))
        let drivers = try XCTUnwrap(vm.drives.first)
        XCTAssertEqual(vm.path + "/usb-cdrom-windows-drivers-0.iso", drivers.path)
        XCTAssertGreaterThan(try XCTUnwrap(FileManager.default.attributesOfItem(atPath: drivers.path)[.size] as? Int), 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: vm.path + "/__MACOSX"))
    }

    func testLinuxGetsNoAuxiliaryDrives() throws {
        let vm = makeVM(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_ARM64)

        QemuUtils.createAuxiliaryDriveFilesOnDisk(vm)

        XCTAssertEqual([], vm.drives.map(\.mediaType))
        XCTAssertEqual([], try FileManager.default.contentsOfDirectory(atPath: vm.path))
    }

    func testIntelMacGuestsGetOpenCore() throws {
        let vm = makeVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_MONTEREY, architecture: QemuConstants.ARCH_X64)

        QemuUtils.createAuxiliaryDriveFilesOnDisk(vm)

        XCTAssertEqual(QemuUtils.requiresOpenCore(vm) ? [QemuConstants.MEDIATYPE_OPENCORE] : [], vm.drives.map(\.mediaType))
        XCTAssertFalse(QemuUtils.requiresOpenCore(makeVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_MONTEREY, architecture: QemuConstants.ARCH_ARM64)))
        XCTAssertFalse(QemuUtils.requiresOpenCore(makeVM(os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_WINDOWS_11, architecture: QemuConstants.ARCH_X64)))
    }

    func testDeleteAuxiliaryFilesOfArmVMs() throws {
        let vm = makeVM(architecture: QemuConstants.ARCH_ARM64)
        QemuUtils.populateUEFIConfig(virtualMachine: vm)
        vm.addVirtualDrive(VirtualDrive(path: vm.path + "/nvram-0", name: "nvram-0", format: QemuConstants.FORMAT_RAW, mediaType: QemuConstants.MEDIATYPE_NVRAM, size: 0))
        try Data().write(to: URL(fileURLWithPath: vm.path + "/nvram-0"))

        QemuUtils.deleteAuxiliaryDriveFilesOnDisk(vm)

        XCTAssertEqual([QemuConstants.MEDIATYPE_EFI_VARS], vm.drives.map(\.mediaType))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vm.path + "/efi-0.fd"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vm.path + "/nvram-0"))
    }

    func testRemoveOpenCore() throws {
        let vm = makeVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_MONTEREY, architecture: QemuConstants.ARCH_X64)
        try Data().write(to: URL(fileURLWithPath: vm.path + "/opencore-0.img"))

        QemuUtils.removeOpenCoreConfig(virtualMachine: vm)

        XCTAssertFalse(FileManager.default.fileExists(atPath: vm.path + "/opencore-0.img"))
    }

    func testExportToParallels() throws {
        try XCTSkipUnless(Utils.hostArchitecture() == QemuConstants.HOST_ARM64, "macOS Apple VMs need an Apple silicon Mac")
        let vm = makeVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_VENTURA, architecture: QemuConstants.ARCH_ARM64)
        vm.type = MacMulatorConstants.APPLE_VM
        vm.displayName = "My Ventura"
        let files = [
            VirtualizationFrameworkSupport.AUXILIARY_STORAGE_NAME + "-0": VMImportExportHelper.PARALLELS_AUXILIARY_STORAGE_NAME,
            "disk-0.qvd": VMImportExportHelper.PARALLELS_DISK_NAME,
            VirtualizationFrameworkSupport.HARDWARE_MODEL_NAME + "-0": VMImportExportHelper.PARALLELS_HARDWARE_MODEL_NAME,
            VirtualizationFrameworkSupport.MACHINE_IDENTIFIER_NAME + "-0": VMImportExportHelper.PARALLELS_MACHINE_IDENTIFIER_NAME,
        ]
        for name in files.keys {
            try Data(name.utf8).write(to: URL(fileURLWithPath: vm.path + "/" + name))
        }
        let destination = root.appendingPathComponent("Export")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)

        try VMImportExportHelper.exportVmToParallels(vm: vm, destinationPath: destination.path)

        let package = destination.path + "/My Ventura." + VMImportExportHelper.PARALLELS_EXTENSION
        for (source, target) in files {
            XCTAssertEqual(Data(source.utf8), FileManager.default.contents(atPath: package + "/" + target), target)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: package + "/id.txt"))
        XCTAssertThrowsError(try VMImportExportHelper.exportVmToParallels(vm: vm, destinationPath: destination.path))
    }

    func testExportToParallelsFailsWithoutTheVMFiles() throws {
        try XCTSkipUnless(Utils.hostArchitecture() == QemuConstants.HOST_ARM64, "macOS Apple VMs need an Apple silicon Mac")
        let vm = makeVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_VENTURA, architecture: QemuConstants.ARCH_ARM64)
        vm.type = MacMulatorConstants.APPLE_VM

        XCTAssertThrowsError(try VMImportExportHelper.exportVmToParallels(vm: vm, destinationPath: root.path))
    }

    private func makeVM(os: String = QemuConstants.OS_LINUX, subtype: String = QemuConstants.SUB_DEBIAN, architecture: String) -> VirtualMachine {
        let vm = VirtualMachineFactory.makeVirtualMachine(os: os, subtype: subtype, architecture: architecture)
        vm.path = root.appendingPathComponent(UUID().uuidString).path
        try? FileManager.default.createDirectory(atPath: vm.path, withIntermediateDirectories: true)
        return vm
    }

    private func firmwareFiles(of vm: VirtualMachine) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: vm.path).filter { $0.hasSuffix(".fd") }.sorted()
    }

    private func resource(_ name: String) throws -> Data {
        try Data(contentsOf: URL(fileURLWithPath: XCTUnwrap(Bundle.main.path(forResource: name, ofType: nil))))
    }
}
