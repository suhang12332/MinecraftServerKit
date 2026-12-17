//
//  MinecraftServerInfo.swift
//  MinecraftServerKit
//
//  © 2025 Swift Craft Launcher Team. All rights reserved.
//

import Foundation

/// Represents information about a Minecraft server.
public struct MinecraftServerInfo: Codable, Sendable {
    /// The server version information.
    public struct Version: Codable, Sendable {
        public let name: String
        public let `protocol`: Int?

        public init(name: String, `protocol`: Int? = nil) {
            self.name = name
            self.protocol = `protocol`
        }
    }

    /// The player information.
    public struct Players: Codable, Sendable {
        public let max: Int
        public let online: Int
        public let sample: [Player]?

        public struct Player: Codable, Sendable {
            public let name: String
            public let id: String?

            public init(name: String, id: String? = nil) {
                self.name = name
                self.id = id
            }
        }

        public init(max: Int, online: Int, sample: [Player]? = nil) {
            self.max = max
            self.online = online
            self.sample = sample
        }
    }

    /// The server description (MOTD).
    public struct Description: Codable, Sendable {
        public let text: String?
        public let extra: [DescriptionElement]?

        /// A description element that can be either a string or a nested Description object.
        public enum DescriptionElement: Codable, Sendable {
            case string(String)
            case object(Description)

            public init(from decoder: Decoder) throws {
                let container = try decoder.singleValueContainer()
                if let string = try? container.decode(String.self) {
                    self = .string(string)
                } else {
                    let object = try container.decode(Description.self)
                    self = .object(object)
                }
            }

            public func encode(to encoder: Encoder) throws {
                var container = encoder.singleValueContainer()
                switch self {
                case let .string(string):
                    try container.encode(string)
                case let .object(description):
                    try container.encode(description)
                }
            }

            public var plainText: String {
                switch self {
                case let .string(string):
                    return string
                case let .object(description):
                    return description.plainText
                }
            }
        }

        public init(text: String? = nil, extra: [DescriptionElement]? = nil) {
            self.text = text
            self.extra = extra
        }

        /// Returns the plain text description with formatting codes removed.
        public var plainText: String {
            var result = ""
            if let text {
                result += stripFormatCodes(text)
            }
            if let extra {
                result += extra.map(\.plainText).joined()
            }
            return result
        }

        /// Removes Minecraft formatting codes from the text.
        private func stripFormatCodes(_ text: String) -> String {
            var result = text
            while let range = result.range(of: "§") {
                let startIndex = range.lowerBound
                let endIndex = result.index(startIndex, offsetBy: 2, limitedBy: result.endIndex) ?? result.endIndex
                result.removeSubrange(startIndex ..< endIndex)
            }
            return result
        }
    }

    public let version: Version?
    public let players: Players?
    public let description: Description
    /// Base64-encoded server icon.
    public let favicon: String?
    /// Mod information, if available.
    public let modinfo: ModInfo?

    public struct ModInfo: Codable, Sendable {
        public let type: String
        public let modList: [Mod]?

        public struct Mod: Codable, Sendable {
            public let modid: String
            public let version: String

            public init(modid: String, version: String) {
                self.modid = modid
                self.version = version
            }
        }

        public init(type: String, modList: [Mod]? = nil) {
            self.type = type
            self.modList = modList
        }
    }

    public init(
        version: Version? = nil,
        players: Players? = nil,
        description: Description,
        favicon: String? = nil,
        modinfo: ModInfo? = nil,
    ) {
        self.version = version
        self.players = players
        self.description = description
        self.favicon = favicon
        self.modinfo = modinfo
    }
}
