import Foundation

struct HomeFeedSection: Identifiable, Sendable {
    let id: String
    let title: String?
    var videos: [Video]
    var continuation: String?
    var isLoadingMore: Bool = false
}

struct HomeFeed: Sendable {
    let sections: [HomeFeedSection]
    let continuationToken: String?
}
