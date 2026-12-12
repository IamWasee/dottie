//
//  DottieReplyJSON.swift
//  leanring-buddy
//
//  Reads the JSON object out of a model's reply, which often wraps it in
//  words or a code fence. Foundation only, so it can be unit tested.
//

import Foundation

enum DottieReplyJSON {
    /// The object between the reply's first "{" and its last "}", or nil
    /// when there isn't one that parses.
    static func object(in replyText: String) -> [String: Any]? {
        guard let jsonStart = replyText.firstIndex(of: "{"),
              let jsonEnd = replyText.lastIndex(of: "}"),
              jsonStart < jsonEnd,
              let jsonData = String(replyText[jsonStart...jsonEnd]).data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any]
    }
}
