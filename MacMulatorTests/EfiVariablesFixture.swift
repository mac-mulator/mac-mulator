//
//  EfiVariablesFixture.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

enum EfiPaths {
    private static let endOfPath = Data([0x7F, 0xFF, 4, 0])
    static let firmwareFilePath = Data([4, 7, 20, 0]) + Data(count: 16) + Data([4, 6, 20, 0]) + Data(count: 16) + endOfPath
    static let pciDiskPath = Data([2, 1, 12, 0, 0xD0, 0x41, 3, 10, 0, 0, 0, 0, 1, 1, 6, 0, 0, 6]) + endOfPath
    static let bootLoaderPath = Data([4, 1, 42, 0]) + Data(count: 38) + Data([4, 4, 10, 0]) + Data("\\a\0".utf16.flatMap { [UInt8($0), 0] }) + endOfPath
}

extension XCTestCase {
    func readFirmware(_ template: String) throws -> Data {
        try Data(contentsOf: URL(fileURLWithPath: XCTUnwrap(Bundle.main.path(forResource: template, ofType: nil))))
    }

    func bootOption(_ description: String, path: Data, isActive: Bool = true) -> Data {
        Data([isActive ? 1 : 0, 0, 0, 0, UInt8(path.count), 0]) + utf16(description) + path
    }

    private func utf16(_ string: String) -> Data {
        Data((string + "\0").utf16.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] })
    }

    /// Appends variables to the store of a firmware, as EDK II does
    func addingVariables(_ variables: [(String, Data)], to firmware: Data, state: UInt8 = 0x3F) -> Data {
        var result = firmware
        let size: (Int) -> Int = { offset in (0 ..< 4).reduce(0) { $0 | Int(result[offset + $1]) << (8 * $1) } }
        var offset = 0x64
        while result[offset] == 0xAA, result[offset + 1] == 0x55 {
            offset = (offset + 60 + size(offset + 36) + size(offset + 40) + 3) & ~3
        }
        for (name, data) in variables {
            let encodedName = utf16(name)
            var variable = Data([0xAA, 0x55, state, 0, 7, 0, 0, 0]) + Data(count: 28)
            variable += Data([UInt8(encodedName.count), 0, 0, 0, UInt8(data.count), 0, 0, 0])
            variable += Data([0x61, 0xDF, 0xE4, 0x8B, 0xCA, 0x93, 0xD2, 0x11, 0xAA, 0x0D, 0x00, 0xE0, 0x98, 0x03, 0x2B, 0x8C])
            variable += encodedName + data
            result.replaceSubrange(offset ..< offset + variable.count, with: variable)
            offset = (offset + variable.count + 3) & ~3
        }
        return result
    }
}
