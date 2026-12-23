//
//  DottieAnchorFinder.swift
//  leanring-buddy
//
//  Finds where a drawing's anchors really are (drawing plan PR 1 and 2,
//  Wasee 23 Dec). One sharp screenshot is read on the Mac (Apple's text
//  recognition, every word with its box) while the model guesses boxes on
//  a smaller copy; a word the anchor names that shows on screen gives its
//  exact frame, a control around it gives the control's real frame
//  (Accessibility), and the guess is used only for what neither finds.
//  When every anchor is plain text read on screen, the drawing doesn't
//  wait for the model at all. The same reading finds the anchors again
//  before each step and while the drawing stays up, so marks follow a
//  scroll. DottieAnchorMeasurePlan has the rules.
//

import AppKit
import Foundation
import Vision

@MainActor
enum DottieAnchorFinder {
    /// Sharp enough for 11 pt text on a Retina screen.
    static let maximumScreenshotDimension = 3200
    /// The model gets the smaller copy it always had.
    static let modelScreenshotDimension = 1920

    struct Found {
        /// Measured anchors by lowercased name.
        var anchors: [String: DottieAnchorMeasurePlan.MeasuredAnchor] = [:]
        /// Every line of text read on screen, so labels can keep off it.
        var screenTextFrames: [CGRect] = []

        var frames: [String: CGRect] { anchors.mapValues(\.frame) }
    }

    /// Every anchor's frame, measured where it can be.
    static func locate(_ anchors: [DottieTeaching.Anchor], displayFrame: CGRect, userQuestion: String) async -> Found {
        guard !anchors.isEmpty,
              let sharpImage = await DottieDisplayCapture.captureImage(displayFrame: displayFrame, maximumDimension: maximumScreenshotDimension) else {
            return Found()
        }
        let startedAt = Date()
        let modelLookup: Task<[String: CGRect], Never>? = jpegData(of: sharpImage, maximumDimension: modelScreenshotDimension).map { modelJPEGData in
            Task { await DottieTeaching.modelAnchorFrames(anchors, jpegData: modelJPEGData, displayFrame: displayFrame, userQuestion: userQuestion) }
        }
        let screenLines = await readLines(in: sharpImage, imageArea: displayFrame)

        let descriptions = anchors.map(\.description)
        let modelFrames: [String: CGRect]
        if DottieAnchorMeasurePlan.everyAnchorMeasuredWithoutGuess(descriptions: descriptions, screenLines: screenLines) {
            modelLookup?.cancel()
            modelFrames = [:]
        } else {
            modelFrames = await modelLookup?.value ?? [:]
        }

        var found = Found(screenTextFrames: screenLines.map { line in
            line.words.reduce(CGRect.null) { $0.union($1.frame) }
        })
        for anchor in anchors {
            let name = anchor.name.lowercased()
            guard var measured = DottieAnchorMeasurePlan.measuredAnchor(
                description: anchor.description, modelFrame: modelFrames[name], screenLines: screenLines
            ) else { continue }
            if DottieAnchorMeasurePlan.describesControl(anchor.description) {
                let controlFrame = AccessibilitySnap.refinedFrame(measured.frame)
                if controlFrame != measured.frame {
                    measured = DottieAnchorMeasurePlan.MeasuredAnchor(frame: controlFrame, source: .accessibility,
                                                                      wantedText: measured.wantedText, textFrame: measured.textFrame)
                }
            }
            found.anchors[name] = measured
        }
        let countsBySource = Dictionary(grouping: found.anchors.values, by: \.source).mapValues(\.count)
        let sourceSummary = countsBySource.map { "\($0.value) by \($0.key.rawValue)" }.sorted().joined(separator: ", ")
        DottieLog.notice("✏️ Found \(found.anchors.count) of \(anchors.count) anchors (\(sourceSummary)) in \(String(format: "%.1f", Date().timeIntervalSince(startedAt))) s")
        return found
    }

    /// The anchors found again on a fresh look, for those whose words are
    /// known. An anchor whose words aren't found keeps its frame and is
    /// named in `missing`.
    static func followed(_ anchors: [String: DottieAnchorMeasurePlan.MeasuredAnchor], names: Set<String>,
                         displayFrame: CGRect) async -> (anchors: [String: DottieAnchorMeasurePlan.MeasuredAnchor], missing: Set<String>) {
        let followable = anchors.filter { names.contains($0.key) && $0.value.wantedText != nil && $0.value.textFrame != nil }
        guard !followable.isEmpty,
              let sharpImage = await DottieDisplayCapture.captureImage(displayFrame: displayFrame, maximumDimension: maximumScreenshotDimension) else {
            return (anchors, [])
        }
        var updated = anchors
        var missing: Set<String> = []
        for (name, anchor) in followable {
            guard let wantedText = anchor.wantedText, let textFrame = anchor.textFrame else { continue }
            let searchArea = DottieAnchorMeasurePlan.followSearchArea(around: textFrame, displayFrame: displayFrame)
            guard let searchImage = cropped(sharpImage, to: searchArea, displayFrame: displayFrame) else { continue }
            let screenLines = await readLines(in: searchImage, imageArea: searchArea)
            guard let newTextFrame = DottieAnchorMeasurePlan.followedFrame(
                of: wantedText, previousFrame: textFrame, in: screenLines, maximumMove: max(searchArea.width, searchArea.height)
            ) else {
                missing.insert(name)
                continue
            }
            updated[name] = anchor.moved(toTextFrame: newTextFrame)
        }
        return (updated, missing)
    }

    // MARK: - Reading the screen

    /// Every line of text in the image, each word with its frame in global
    /// AppKit points. `imageArea` is the global rect the image shows.
    static func readLines(in image: CGImage, imageArea: CGRect) async -> [DottieAnchorMeasurePlan.ScreenLine] {
        await Task.detached(priority: .userInitiated) { () -> [DottieAnchorMeasurePlan.ScreenLine] in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            do {
                try handler.perform([request])
            } catch {
                return []
            }
            // Vision's boxes are 0-1 across the image with a bottom-left
            // origin, the same way up as AppKit.
            func globalFrame(_ normalizedBox: CGRect) -> CGRect {
                CGRect(x: imageArea.minX + normalizedBox.minX * imageArea.width,
                       y: imageArea.minY + normalizedBox.minY * imageArea.height,
                       width: normalizedBox.width * imageArea.width,
                       height: normalizedBox.height * imageArea.height)
            }
            return (request.results ?? []).compactMap { observation -> DottieAnchorMeasurePlan.ScreenLine? in
                guard let candidate = observation.topCandidates(1).first else { return nil }
                let lineText = candidate.string
                var words: [DottieAnchorMeasurePlan.ScreenWord] = []
                var searchStart = lineText.startIndex
                for wordText in lineText.split(whereSeparator: \.isWhitespace) {
                    guard let wordRange = lineText.range(of: wordText, range: searchStart..<lineText.endIndex) else { continue }
                    searchStart = wordRange.upperBound
                    let wordBox = (try? candidate.boundingBox(for: wordRange))?.boundingBox ?? observation.boundingBox
                    words.append(DottieAnchorMeasurePlan.ScreenWord(text: String(wordText), frame: globalFrame(wordBox)))
                }
                return words.isEmpty ? nil : DottieAnchorMeasurePlan.ScreenLine(words: words)
            }
        }.value
    }

    /// The part of a display's picture that shows a global rect.
    private static func cropped(_ image: CGImage, to area: CGRect, displayFrame: CGRect) -> CGImage? {
        guard !area.isNull, area.width > 10, area.height > 10 else { return nil }
        let pixelsPerPoint = CGFloat(image.width) / displayFrame.width
        let pixelRect = CGRect(
            x: (area.minX - displayFrame.minX) * pixelsPerPoint,
            y: (displayFrame.maxY - area.maxY) * pixelsPerPoint,
            width: area.width * pixelsPerPoint,
            height: area.height * pixelsPerPoint
        ).integral
        return image.cropping(to: pixelRect)
    }

    /// A smaller JPEG of the sharp capture, for the model.
    private static func jpegData(of image: CGImage, maximumDimension: Int) -> Data? {
        let scale = min(1, CGFloat(maximumDimension) / CGFloat(max(image.width, image.height)))
        let width = max(1, Int(CGFloat(image.width) * scale))
        let height = max(1, Int(CGFloat(image.height) * scale))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let smallImage = context.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: smallImage).representation(using: .jpeg, properties: [.compressionFactor: 0.85])
    }
}
