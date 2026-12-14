import Foundation

/// A minimal CBOR encoder (RFC 8949) for the attestation object and the COSE key of the
/// software authenticator. It writes the deterministic form: definite lengths and the
/// shortest form of each argument. The caller gives the map keys in their order.
enum CBOR {
  indirect enum Value {
    case unsigned(UInt64)
    case negative(Int64)
    case bytes(Data)
    case text(String)
    case array([Value])
    case map([(Value, Value)])

    static func int(_ value: Int) -> Value {
      value >= 0 ? .unsigned(UInt64(value)) : .negative(Int64(value))
    }
  }

  static func encode(_ value: Value) -> Data {
    var data = Data()
    write(value, to: &data)
    return data
  }

  private static func write(_ value: Value, to data: inout Data) {
    switch value {
    case .unsigned(let number):
      head(0, number, to: &data)
    case .negative(let number):
      head(1, UInt64(-1 - number), to: &data)
    case .bytes(let bytes):
      head(2, UInt64(bytes.count), to: &data)
      data.append(bytes)
    case .text(let text):
      let bytes = Data(text.utf8)
      head(3, UInt64(bytes.count), to: &data)
      data.append(bytes)
    case .array(let items):
      head(4, UInt64(items.count), to: &data)
      for item in items { write(item, to: &data) }
    case .map(let pairs):
      head(5, UInt64(pairs.count), to: &data)
      for (key, item) in pairs {
        write(key, to: &data)
        write(item, to: &data)
      }
    }
  }

  private static func head(_ major: UInt8, _ argument: UInt64, to data: inout Data) {
    let type = major << 5
    switch argument {
    case 0..<24:
      data.append(type | UInt8(argument))
    case 24...0xff:
      data.append(type | 24)
      data.append(UInt8(argument))
    case 0x100...0xffff:
      data.append(type | 25)
      data.append(contentsOf: [UInt8(argument >> 8), UInt8(argument & 0xff)])
    case 0x1_0000...0xffff_ffff:
      data.append(type | 26)
      data.append(contentsOf: (0..<4).reversed().map { UInt8((argument >> ($0 * 8)) & 0xff) })
    default:
      data.append(type | 27)
      data.append(contentsOf: (0..<8).reversed().map { UInt8((argument >> ($0 * 8)) & 0xff) })
    }
  }
}
