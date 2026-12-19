//
//  VideoStatsPlaybackStartedResponse.swift
//  YouTubeKit
//
//  Created by Alexandru Laurus on 20/12/2026.
//

import Foundation
import YouTubeKit

public struct VideoStatsPlaybackResponse: YouTubeResponse {
    public static let headersType: HeaderTypes = .customHeaders("playback")
    
    public static let parametersValidationList: ValidationList = [:]
    
    // Overwrite the data processing
    public static func decodeData(data: Data) throws -> VideoStatsPlaybackResponse {

        let body = String(decoding: data, as: UTF8.self)
        
        // TODO: throw in case logged out
        return VideoStatsPlaybackResponse()
    }
    
    public static func decodeJSON(json: JSON) throws -> VideoStatsPlaybackResponse {
        let toReturn = VideoStatsPlaybackResponse()
        return toReturn
    }
    
}
