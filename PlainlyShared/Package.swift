// swift-tools-version: 6.3
//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import PackageDescription


let package = Package(
    name: "PlainlyShared",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v18),
        .macOS(.v15)
    ],
    products: [
        .library(name: "PlainlyShared", targets: ["PlainlyShared"]),
        .library(name: "PlainlyStudyDefinitions", targets: ["PlainlyStudyDefinitions"]),
        .library(name: "PlainlyVoice", targets: ["PlainlyVoice"]),
        .executable(name: "PlainlyCLI", targets: ["PlainlyCLI"])
    ],
    dependencies: [
        .package(url: "https://github.com/SchmiedmayerLab/Grove.git", branch: "adaptive-iphone-layouts", traits: [.defaults, "DSTU2"]),
        .package(url: "https://github.com/apple/FHIRModels.git", .upToNextMinor(from: "0.9.4")),
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.7.0")
    ],
    targets: [
        .target(
            name: "PlainlyShared",
            dependencies: [
                .product(name: "GroveFoundation", package: "Grove"),
                .product(name: "ModelsR4", package: "FHIRModels"),
                .product(name: "GroveLLM", package: "Grove"),
                .product(name: "GroveLLMOpenAI", package: "Grove"),
                .product(name: "GroveLocalStorage", package: "Grove"),
                .product(name: "GroveQuestionnaire", package: "Grove"),
                .product(name: "GroveFHIR", package: "Grove")
            ],
            resources: [
                .copy("Resources/Synthetic Patients")
            ],
            swiftSettings: [
                .enableUpcomingFeature("ExistentialAny"),
                .enableUpcomingFeature("InternalImportsByDefault")
            ]
        ),
        .target(
            name: "PlainlyVoice",
            dependencies: [
                .product(name: "GroveLLM", package: "Grove"),
                .product(name: "GroveLLMOpenAI", package: "Grove"),
                .product(name: "GroveLLMOpenAIRealtime", package: "Grove")
            ],
            resources: [
                .process("Resources")
            ],
            swiftSettings: [
                .enableUpcomingFeature("ExistentialAny"),
                .enableUpcomingFeature("InternalImportsByDefault")
            ]
        ),
        .target(
            name: "PlainlyStudyDefinitions",
            dependencies: [
                "PlainlyShared",
                .product(name: "ModelsR4", package: "FHIRModels")
            ],
            swiftSettings: [
                .enableUpcomingFeature("ExistentialAny"),
                .enableUpcomingFeature("InternalImportsByDefault")
            ]
        ),
        .executableTarget(
            name: "PlainlyCLI",
            dependencies: [
                "PlainlyShared",
                "PlainlyStudyDefinitions",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "GroveHealthKit", package: "Grove")
            ],
            swiftSettings: [
                .enableUpcomingFeature("ExistentialAny")
            ]
        ),
        .testTarget(
            name: "PlainlyVoiceTests",
            dependencies: ["PlainlyVoice"]
        ),
        .testTarget(
            name: "PlainlySharedTests",
            dependencies: [
                "PlainlyShared",
                "PlainlyStudyDefinitions",
                "PlainlyCLI",
                .product(name: "GroveQuestionnaireFHIR", package: "Grove"),
                .product(name: "ModelsR4", package: "FHIRModels")
            ]
        )
    ]
)
