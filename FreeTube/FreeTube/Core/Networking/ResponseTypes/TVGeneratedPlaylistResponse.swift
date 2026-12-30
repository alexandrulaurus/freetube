//
//  TVMoreVideoInfosResponse.swift
//  FreeTube
//
//  Created by Alexandru Laurus on 17/12/2026.
//

import Foundation
import YouTubeKit

public struct TVGeneratedPlaylistResponse: YouTubeResponse {
    public static let headersType: HeaderTypes = .customHeaders("userMixVideos")
    
    public static let parametersValidationList: ValidationList = [
        .videoId: .videoIdValidator,
        .playlistId: .playlistIdWithRDPrefixValidator
    ]
    
    /// Title of the video.
    public var videoTitle: String?
    
    /// Two strings representing the views count.
    ///
    /// e.g: `shortViewsCount` could be "334 k views" and `fullViewsCount` could be "334 977 views".
    public var viewsCount: (shortViewsCount: String?, fullViewsCount: String?)
    
    /// Two string representing the time the video was posted.
    ///
    /// e.g: `postedDate` could be "1 oct. 2023" and `relativePostedDate` could be "2 weeks ago".
    public var timePosted: (postedDate: String?, relativePostedDate: String?)
    
    /// Channel that posted the video.
    public var channel: YTChannel?
    
    /// Description of the video.
    ///
    /// To get the full text description you can do
    /// ```swift
    /// let myVideoResponse: MoreVideoInfosResponse
    /// if let splittedVideoDescription = myVideoResponse.videoDescription {
    ///     let myFullDescription = splittedVideoDescription.map({$0.text ?? ""}).joined()
    /// }
    /// ```
    public var videoDescription: [YouTubeDescriptionPart]?
    
    /// Comment that YouTube chooses and that is supposed to introduce the comments section.
    ///
    /// On YouTube's desktop version it is the comment right after the channel at the bottom of the player.
    /// The `avatar` represents the avatar of the user who published the comment and `teaserText` is a part of this comment (can be the entire comment if it is short enough).
    public var teaserComment: (avatar: [YTThumbnail]?, teaserText: String?)
    
    /// Token that can be used to fetch the comments section.
    public var commentsContinuationToken: String?
    
    /// String representing the count of comments on the video.
    public var commentsCount: String?
    
    /// Videos recommended by YouTube that go along the one that is currently playing.
    ///
    /// On YouTube's desktop version they are the videos on the right.
    public var recommendedVideos: [any YTSearchResult] = []
    
    /// Continuation token that can be used to fetch more recommended videos.
    public var recommendedVideosContinuationToken: String?
    
    /// Chapters of the video.
    public var chapters: [Chapter]?
    
    /// String representing the count of likes the video has.
    ///
    /// `defaultState` represents the count of like without the user's like (if he did like) and `clickedState` represents the new count of likes after the user clicked on the like button.
    public var likesCount: (defaultState: String?, clickedState: String?)
    
    /// Data that is normally present if authentication cookies when the request was made.
    public var authenticatedInfos: AuthenticatedData?
    
    public init(videoTitle: String? = nil,
                viewsCount: (shortViewsCount: String?, fullViewsCount: String?) = (nil, nil),
                timePosted: (postedDate: String?, relativePostedDate: String?) = (nil, nil),
                channel: YTChannel? = nil,
                videoDescription: [YouTubeDescriptionPart]? = nil,
                teaserComment: (avatar: [YTThumbnail]?, teaserText: String?) = (nil, nil),
                commentsContinuationToken: String? = nil,
                commentsCount: String? = nil,
                recommendedVideos: [any YTSearchResult] = [],
                recommendedVideosContinuationToken: String? = nil,
                chapters: [Chapter]? = nil,
                likesCount: (defaultState: String?, clickedState: String?) = (nil, nil),
                authenticatedInfos: AuthenticatedData? = nil) {
        
        self.videoTitle = videoTitle
        self.viewsCount = viewsCount
        self.timePosted = timePosted
        self.channel = channel
        self.videoDescription = videoDescription
        self.teaserComment = teaserComment
        self.commentsContinuationToken = commentsContinuationToken
        self.commentsCount = commentsCount
        self.recommendedVideos = recommendedVideos
        self.recommendedVideosContinuationToken = recommendedVideosContinuationToken
        self.chapters = chapters
        self.likesCount = likesCount
        self.authenticatedInfos = authenticatedInfos
    }
    
    public static func decodeJSON(json: JSON) -> TVGeneratedPlaylistResponse {
        var toReturn = TVGeneratedPlaylistResponse()
        
        var isAccountConnected: Bool = false
        if let loggedIn = json["responseContext"]["serviceTrackingParams"]
            .arrayValue
            .flatMap({ $0["params"].arrayValue })
            .first(where: { $0["key"].string == "logged_in" })?["value"].string,
           loggedIn == "1" {
            // Response was made with authentication cookies
            isAccountConnected = true
            toReturn.authenticatedInfos = AuthenticatedData(likeStatus: nil as YTLikeStatus?)
        }
        
        // MARK: Channel
        
        let panels = json["engagementPanels"].arrayValue
        var channel = YTChannel(channelId: "")
        for panel in panels {
            let renderer = panel["engagementPanelSectionListRenderer"]
            guard renderer["panelIdentifier"].string == "video-description-ep-identifier" else {
                continue
            }
            let items = renderer["content"]["structuredDescriptionContentRenderer"]["items"].arrayValue
            for item in items {
                // Video metadata
                let descriptionHeader = item["videoDescriptionHeaderRenderer"]
                if let title = descriptionHeader["title"]["runs"]
                    .arrayValue
                    .first(where: { $0["text"].exists() })?["text"].string {
                    toReturn.videoTitle = title
                }
                let likes = descriptionHeader["factoid"]
                    .arrayValue
                    .first(where: {$0["factoidRenderer"]["label"]["simpleText"].string == "Likes"})
                if let likesCount = likes?["factoidRenderer"]["value"]["simpleText"].string {
                    toReturn.likesCount.defaultState = likesCount
                }
                let views = descriptionHeader["factoid"]
                    .arrayValue
                    .first(where: {$0["factoidRenderer"]["label"]["simpleText"].string == "Views"})
                if let viewsCount = views?["factoidRenderer"]["value"]["simpleText"].string {
                    toReturn.viewsCount.fullViewsCount = viewsCount
                } else if let viewsCount = descriptionHeader["views"]["simpleText"].string {
                    toReturn.viewsCount.fullViewsCount = viewsCount
                }
                if let publishDate = descriptionHeader["publishDate"]["simpleText"].string {
                    toReturn.timePosted.relativePostedDate = publishDate
                }
                let commentEntryPoint = item["videoDescriptionCommentsSectionRenderer"]["content"]["commentsEntryPointRenderer"]
                if let commentsCount = commentEntryPoint["commentCount"]["simpleText"].string {
                    toReturn.commentsCount = commentsCount
                }
                // Channel information
                let videoOwner = item["videoDescriptionChannelSectionRenderer"]["channel"]["videoOwnerRenderer"]
                if let name = videoOwner["title"]["simpleText"].string {
                    channel.name = name
                }
                // Subscription information
                let subscribeButton = videoOwner["subscribeButton"]["subscribeButtonRenderer"]
                if let channelId = subscribeButton["channelId"].string {
                    channel.channelId = channelId
                }
                if isAccountConnected {
                    toReturn.authenticatedInfos?.subscriptionStatus = subscribeButton["subscribed"].bool
                }
                // Channel thumbnails
                YTThumbnail.appendThumbnails(
                    json: videoOwner["thumbnail"],
                    thumbnailList: &channel.thumbnails
                )
            }
        }
        
        toReturn.channel = channel
        
        // MARK: Description
        if let targetPanel = panels.first(where: {
            $0["engagementPanelSectionListRenderer"]["identifier"]["tag"].string == "expanded-description-engagement-panel"
        }) {
            let descriptionParts = targetPanel["engagementPanelSectionListRenderer"]["content"]["richTextListViewModel"]["segments"]
                .arrayValue
                .compactMap {
                $0["sectionString"]["content"].string.map {
                    YouTubeDescriptionPart(text: $0)
                }
            }
            toReturn.videoDescription = descriptionParts
        }
        
        // MARK: Chapters
        // TODO: parse chapters
        
        // MARK: Recommendations
        let shelf = json["contents",
                         "singleColumnWatchNextResults",
                         "pivot",
                         "sectionListRenderer",
                         "contents"].arrayValue.first
        if let videos = shelf?["shelfRenderer"]["content"]["horizontalListRenderer"]["items"]
            .arrayValue
            .compactMap({ self.getVideoFromTileRenderer($0["tileRenderer"]) }) {
                toReturn.recommendedVideos.append(contentsOf: videos)
            }
        
        // MARK: Continuation
        toReturn.recommendedVideosContinuationToken = shelf?["shelfRenderer"]["content"]["horizontalListRenderer"]["continuations"]
            .arrayValue
            .first?["nextRadioContinuationData"]["continuation"].string
        
        return toReturn
    }
    
    private static func getVideoFromTileRenderer(_ json: JSON) -> YTVideo? {
        guard let videoId = json["contentId"].string, json["contentType"] != "TILE_CONTENT_TYPE_CHANNEL" else { return nil }
        
        var video = YTVideo(videoId: videoId)
        if json["contentType"] == "TILE_CONTENT_TYPE_PLAYLIST",
           videoId.hasPrefix("RD") {
            video.videoId = String(videoId.dropFirst(2))
        }
                    
        if let title = json["metadata", "tileMetadataRenderer", "title", "simpleText"].string {
            video.title = title
        } else if let title = json["metadata", "tileMetadataRenderer", "title", "runs", 0, "text"].string {
            video.title = title
        }
        
        /// No `channelId` provided in this response but it's not needed, add blank to not refactor `YTLittleChannelInfos`
        var channel = YTLittleChannelInfos(channelId: "")
        let items = json["metadata", "tileMetadataRenderer", "lines"][0]["lineRenderer"]["items"]
        for (idx, item) in items.arrayValue.enumerated() {
            if let text = item["lineItemRenderer"]["text"]["simpleText"].string {
                switch idx {
                case 0:
                    channel.name = text
                    break
                case 3:
                    video.viewCount = text
                    break
                case 5:
                    video.timePosted = text
                    break
                default: break
                }
            }
        }
        video.channel = channel
        
        // TODO: revisit this
        if let badges = json["badges"].array {
            video.memberOnly = badges.contains(where: { $0["metadataBadgeRenderer", "style"].string == "BADGE_STYLE_TYPE_MEMBERS_ONLY" })
        }
        
        if let tileHeaderRenderer = json["header", "tileHeaderRenderer"].dictionary {
            let timeStatus = tileHeaderRenderer["thumbnailOverlays"]?
                .arrayValue
                .compactMap { $0["thumbnailOverlayTimeStatusRenderer"]["text"] }
                .first {
                    $0["simpleText"].string != nil ||
                    $0["runs"].arrayValue.first?["text"].string != nil
                }

            if let timeLength = timeStatus?["simpleText"].string {
                video.timeLength = timeLength
            } else if timeStatus?["runs"].arrayValue.first?["text"].string != nil {
                video.timeLength = "Mix"
            }

            if let thumbnail = tileHeaderRenderer["thumbnail"], thumbnail.dictionary != nil {
                YTThumbnail.appendThumbnails(
                    json: thumbnail,
                    thumbnailList: &video.thumbnails
                )
            }
        }
        
        return video
    }
    
    /// Struct representing the continuation of the recommended videos of the ``TVMixVideoInfosResponse``.
    public struct Continuation: AuthenticatedResponse, ResponseContinuation {
        public static let headersType: HeaderTypes = .customHeaders("userMixVideosContinuation")
        
        public static let parametersValidationList: ValidationList = [.continuation: .existenceValidator]
        
        public var results: [any YTSearchResult] = []
        
        public var continuationToken: String?
        
        public var isDisconnected: Bool = true
        
        public static func decodeJSON(json: JSON) -> TVGeneratedPlaylistResponse.Continuation {
            var toReturn = Continuation()
            
            toReturn.isDisconnected = false
            
            let listContinuation = json["continuationContents","horizontalListContinuation"]
            
            // MARK: Continuation
            toReturn.continuationToken = listContinuation["continuations"]
                .arrayValue
                .first?["nextRadioContinuationData"]["continuation"].string
            
            // MARK: Recommendations
            for tile in listContinuation["items"].arrayValue {
                if let video = getVideoFromTileRenderer(tile["tileRenderer"]) {
                    toReturn.results.append(video)
                }
            }
            
            return toReturn
        }
    }
    
    /// Struct representing the data about the video that concerns the account that was used to make the requests (the cookies).
    public struct AuthenticatedData: Codable, Sendable {
        public init(likeStatus: YTLikeStatus? = nil, subscriptionStatus: Bool? = nil) {
            self.likeStatus = likeStatus
            self.subscriptionStatus = subscriptionStatus
        }
        
        @available(*, deprecated, message: "This init will be removed in a future YouTubeKit version, please use YTLikeStatus instead.")
        public init(likeStatus: LikeStatus? = nil, subscriptionStatus: Bool? = nil) {
            let realLikeStatus: YTLikeStatus? = {
                switch likeStatus {
                case .liked:
                    return .liked
                case .disliked:
                    return .disliked
                case .nothing:
                    return .nothing
                case .none:
                    return nil
                }
            }()

            self.likeStatus = realLikeStatus
            self.subscriptionStatus = subscriptionStatus
        }
        
        /// Like status for the video of the account.
        public var likeStatus: YTLikeStatus?
        
        /// Boolean indicating whether the account is subscribed to the channel that posted the video or not.
        public var subscriptionStatus: Bool?
        
        /// Enum representing the different "appreciation" status of the account for the video.
        @available(*, deprecated, message: "This enum will be removed in a future YouTubeKit version, please use YTLikeStatus instead.")
        public enum LikeStatus: Codable, Sendable {
            case liked
            case disliked
            case nothing
        }
    }
    
    /// Struct representing a part of the video's description.
    public struct YouTubeDescriptionPart: Codable, Sendable {
        public init(text: String? = nil, role: YouTubeDescriptionPartRole? = nil, style: YouTubeDescriptionPartStyle = .normalText) {
            self.text = text
            self.role = role
            self.style = style
        }
        
        /// Text of the part.
        public var text: String?
        
        /// Role of the description part.
        public var role: YouTubeDescriptionPartRole?
        
        /// Style of the description part.
        public var style: YouTubeDescriptionPartStyle = .normalText
        
        /// Enum representing the different description part roles that the text could have.
        public enum YouTubeDescriptionPartRole: Codable, Sendable {
            /// Contains the URL of the link.
            case link(URL)
            
            /// Contains the start time in seconds of the chapter.
            case chapter(Int)
            
            /// Contains the channel's id.
            case channel(String)
            
            /// Contains the video's id.
            case video(String)
            
            /// Contains the playlist's id.
            case playlist(String)
        }
        
        /// Style that this part adopts on YouTube's website.
        public enum YouTubeDescriptionPartStyle: Codable, Sendable {
            case normalText
            case blue
            
            /// YouTube provides a custom UI for links that point to other YouTube content.
            case custom
        }
    }
    
    /// Struct representing a chapter of the video.
    public struct Chapter: Codable, Sendable {
        public init(title: String? = nil, thumbnail: [YTThumbnail] = [], startTimeSeconds: Int? = nil, timeDescriptions: (shortTimeDescription: String?, textTimeDescription: String?) = (nil, nil)) {
            self.title = title
            self.thumbnail = thumbnail
            self.startTimeSeconds = startTimeSeconds
            self.timeDescriptions = timeDescriptions
        }
        
        /// Title of the chapter.
        public var title: String?
        
        /// Thumbnail representing the chapter.
        ///
        /// Generally a screenshot of the video at the beginning of the chapter.
        public var thumbnail: [YTThumbnail] = []
        
        /// Start time in seconds of the chapter.
        public var startTimeSeconds: Int?
        
        /// Two times descriptions of the chapter.
        ///
        /// `shortTimeDescription` could be "0:00" and `textTimeDescription` could be "0 second".
        public var timeDescriptions: (shortTimeDescription: String?, textTimeDescription: String?)
        
        
        // Codable Conformance
        enum CodingKeys: String, CodingKey {
            case title
            case thumbnail
            case startTimeSeconds
            case shortTimeDescription
            case textTimeDescription
        }
        
        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            
            title = try container.decodeIfPresent(String.self, forKey: .title)
            thumbnail = try container.decodeIfPresent([YTThumbnail].self, forKey: .thumbnail) ?? []
            startTimeSeconds = try container.decodeIfPresent(Int.self, forKey: .startTimeSeconds)
            timeDescriptions.shortTimeDescription = try container.decodeIfPresent(String?.self, forKey: .shortTimeDescription) ?? nil
            timeDescriptions.textTimeDescription = try container.decodeIfPresent(String?.self, forKey: .textTimeDescription) ?? nil
        }
        
        public func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            
            try container.encode(title, forKey: .title)
            try container.encode(thumbnail, forKey: .thumbnail)
            try container.encode(startTimeSeconds, forKey: .startTimeSeconds)
            try container.encode(timeDescriptions.shortTimeDescription, forKey: .shortTimeDescription)
            try container.encode(timeDescriptions.textTimeDescription, forKey: .textTimeDescription)
        }
    }
}
