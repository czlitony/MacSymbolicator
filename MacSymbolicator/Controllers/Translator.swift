//
//  Translator.swift
//  MacSymbolicator
//

import Foundation

public enum Translator {
    enum Error: Swift.Error {
        case couldNotLoadOSAnalytics
        case couldNotFindClass
        case couldNotFindMethod
        case unexpectedOutput
    }

    /// Uses the private system framework OSAnalytics to perform the translation of the IPS crash report into
    /// the old-format crash report, the same way Console.app translates it.
    /// This is "hacky", but it's faster to implement and less error-prone than parsing/translating IPS files ourselves.
    /// That's of course assuming this method/class/framework doesn't change, but let's deal with that when it happens.
    /// ** IPS format is well-documented here:
    /// https://developer.apple.com/documentation/xcode/interpreting-the-json-format-of-a-crash-report
    public static func translatedCrash(forIPSAt path: URL) throws -> String {
        // First, try to preprocess the IPS file to handle mixed JSON/text format
        let preprocessedURL = try preprocessIPSFile(at: path)
        defer {
            // Clean up temporary file
            try? FileManager.default.removeItem(at: preprocessedURL)
        }
        
        guard let bundle = Bundle(path: "/System/Library/PrivateFrameworks/OSAnalytics.framework") else {
            throw Error.couldNotLoadOSAnalytics
        }

        guard let klass = bundle.classNamed("OSALegacyXform") as? NSObject.Type else {
            throw Error.couldNotFindClass
        }

        let selector = NSSelectorFromString("transformURL:options:")

        guard klass.responds(to: selector) else {
            throw Error.couldNotFindMethod
        }

        let result = klass.perform(selector, with: preprocessedURL, with: [:]).takeUnretainedValue()

        guard
            let dictionary = result as? NSDictionary,
            let output = dictionary["symbolicated_log"] as? String,
            !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            throw Error.unexpectedOutput
        }

        return output
    }
    
    /// Preprocesses an IPS file to extract only the JSON portion and fix common formatting issues
    private static func preprocessIPSFile(at originalURL: URL) throws -> URL {
        let content = try String(contentsOf: originalURL, encoding: .utf8)
        
        // Find the end of JSON by locating the last closing brace
        guard let lastBraceIndex = content.lastIndex(of: "}") else {
            throw Error.unexpectedOutput
        }
        
        // Extract only the JSON portion (up to and including the last brace)
        let jsonEndIndex = content.index(after: lastBraceIndex)
        let jsonContent = String(content[..<jsonEndIndex])
        
        // Create a temporary file with the cleaned JSON content
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("ips")
        
        try jsonContent.write(to: tempURL, atomically: true, encoding: .utf8)
        
        return tempURL
    }
}
