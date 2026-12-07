import CoreFoundation
import Foundation

enum SideloadlyPlistCompatibility {
    static let metadataKey = "ABSideloadlyCompatibility"
    private static let marker = "com.biios.sideloadly.bplist-reference-width"

    static func addMetadata(to plist: inout [String: Any], bundleID: String) {
        plist[metadataKey] = marker
        var padding: [Any] = [marker]
        while touchesReferenceWidthBoundary(plist, bundleID: bundleID) {
            // Each empty array takes a separate object slot even when scalars are interned.
            padding.append([String]())
            plist[metadataKey] = padding
        }
    }

    private static func touchesReferenceWidthBoundary(_ plist: [String: Any], bundleID: String) -> Bool {
        // v0.80 may record the original ID in ALTBundleIdentifier, then replace the
        // main ID. Replacing one string can change the interned object count by one.
        var withSigningMetadata = plist
        withSigningMetadata["ALTBundleIdentifier"] = bundleID
        let signingCount = objectCount(in: withSigningMetadata)
        let unsignedCount = objectCount(in: plist)
        let possibleCounts = (min(unsignedCount, signingCount) - 1)...(max(unsignedCount, signingCount) + 1)
        return [256, 65_536].contains(where: possibleCounts.contains)
    }

    /// The signing writer emits each container and interns scalar values by type and value.
    static func objectCount(in plist: [String: Any]) -> Int {
        enum Scalar: Hashable {
            case boolean(Bool)
            case integer(String)
            case real(Double)
            case other(AnyHashable)
        }
        var scalars = Set<Scalar>()
        var objectCount = 0

        func visit(_ value: Any) {
            switch value {
            case let dictionary as [String: Any]:
                objectCount += 1
                for (key, child) in dictionary {
                    visit(key)
                    visit(child)
                }
            case let array as [Any]:
                objectCount += 1
                array.forEach(visit)
            case let number as NSNumber:
                if CFGetTypeID(number) == CFBooleanGetTypeID() {
                    scalars.insert(.boolean(number.boolValue))
                } else if ["f", "d"].contains(String(cString: number.objCType)) {
                    scalars.insert(.real(number.doubleValue))
                } else {
                    scalars.insert(.integer(number.stringValue))
                }
            case let scalar as AnyHashable:
                scalars.insert(.other(scalar))
            default:
                objectCount += 1
            }
        }

        visit(plist)
        return objectCount + scalars.count
    }
}
