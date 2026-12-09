//
//  IntegrationTests.swift
//  PocketBase
//
//  Created by Brianna Zamora on 8/11/24.
//

import PocketBase
import Testing
import SwiftData
import Foundation
import TestUtilities

@AuthCollection("users")
struct User {
    @BackRelation(\Post.owner) var posts: [Post] = []
}

@BaseCollection("posts")
struct Post {
    var title: String
    @Relation var owner: User?
    @Relation var tags: [Tag]?
    @BackRelation(\Comment.post) var postComments: [Comment] = []
}

@BaseCollection("tags")
struct Tag {
    var name: String
    @BackRelation(\Post.tags) var posts: [Post] = []
}

@BaseCollection("comments")
struct Comment {
    var text: String
    @Relation var post: Post?
    @Relation var author: User?
}

extension Testing.Tag {
    @Tag static var integration: Self
    @Tag static var localhostRequired: Self
}

// MARK: - Server Configuration

/// Base URL of the PocketBase server the integration tests run against.
///
/// The tests are skipped unless `POCKETBASE_INTEGRATION_URL` is set. Start a server with the
/// schema from `Tests/pocketbase/pb_migrations` via `Tests/pocketbase/serve.sh`, which also
/// prints the variable to export (CI does the same in `.github/workflows/run-tests.yml`).
let integrationServerURL: URL? = ProcessInfo.processInfo
    .environment["POCKETBASE_INTEGRATION_URL"]
    .flatMap(URL.init(string:))

@Suite(
    "PocketBase Integration Tests",
    .serialized,
    .enabled(if: integrationServerURL != nil, "Set POCKETBASE_INTEGRATION_URL to a running PocketBase server")
)
struct PocketBaseIntegrationTests {

    @Test(
        "Happy path through PocketBase",
        .tags(.integration, .localhostRequired)
    )
    @MainActor
    func happyPath() async throws {
        let url = try #require(integrationServerURL)

        // Initialize pocketbase
        let pb = PocketBase(
            url: url,
            authStore: AuthStore(
                keychain: MockKeychain.self,
                service: #function,
                defaults: UserDefaultsSpy(suiteName: #function)
            )
        )

        // Define the user collection
        let users = pb.collection(User.self)

        // Logout as setup for previously failed tests (for development)
        await users.logout()

        await #expect(throws: NetworkError.self, performing: {
            // Shouldn't be logged in yet
            try await users.authRefresh()
        })

        // list authentication methods

        let methods = try await users.listAuthMethods()

        #expect(methods.emailPassword)

        // Create a new user
        let password = "Test1234%"
        var user = try await users.create(
            User(),
            password: password,
            passwordConfirm: password
        )
        #expect(user.collectionId.isEmpty == false)
        #expect(user.email == nil)
        #expect(user.verified == false)
        #expect(user.emailVisibility == false)
        let username = user.username

        await #expect(throws: NetworkError.self, performing: {
            // Still shouldn't be logged in yet
            try await users.authRefresh()
        })

        // Auth store should be empty prior to authentication
        #expect(pb.authStore.isValid == false)
        #expect(pb.authStore.token == nil)
        #expect(try pb.authStore.record() as User? == nil)

        // Login
        user = try await users.login(
            with: .identity(
                username,
                password: password
            )
        )

        #expect(user.username == username)

        // Auth store should now be valid with data
        #expect(pb.authStore.isValid == true)
        #expect(pb.authStore.token?.isEmpty == false)

        // Should now be logged in and this shouldn't throw
        try await users.authRefresh()

        let tags = pb.collection(Tag.self)

        let tag1 = try await tags.create(Tag(name: "Meow"))
        let tag2 = try await tags.create(Tag(name: "Purr"))
        let tag3 = try await tags.create(Tag(name: "Woof"))

        // Create a post
        let posts = pb.collection(Post.self)
        var events: [RecordEvent<Post>] = []
        let stream = try await posts.events()

        Task { @MainActor in
            for await event in stream {
                events.append(event)
            }
        }

        var post = try await posts.create(
            Post(
                title: "Hello World",
                owner: user.id,
                tags: [tag1.id, tag2.id, tag3.id]
            )
        )
        var allPosts = try await posts.list()
        await waitUntil { events.map(\.action) == [.create] }
        #expect(events.map(\.action) == [.create])
    //    #expect(events.map(\.record) == allPosts.items)
        #expect(allPosts.items.count == 1)
        #expect(allPosts.items.first == post)
        #expect(post.id != nil)
        #expect(post.title == "Hello World")
        #expect(post.tags == [tag1, tag2, tag3])

        // Update a post
        post.title = "Updated Title"
        post = try await posts.update(post)
        #expect(post.title == "Updated Title")

        await waitUntil { events.map(\.action) == [.create, .update] }
        #expect(events.map(\.action) == [.create, .update])

        let comments = pb.collection(Comment.self)

        let comment = try await comments.create(
            Comment(
                text: "Hello World",
                post: post.id,
                author: user.id
            )
        )

        #expect(comment.post?.id == post.id)

        // View the same post
        let theSamePost = try await posts.view(id: post.id)
        #expect(post.id == theSamePost.id)
        await waitUntil { events.map(\.action) == [.create, .update] }
        #expect(events.map(\.action) == [.create, .update])

        #expect(theSamePost.postComments.count == 1)
        #expect(theSamePost.postComments.first?.text == comment.text)
        #expect(theSamePost.postComments.first?.id == comment.id)

        try await comments.delete(comment)

        post = try await posts.view(id: post.id)

        #expect(post.postComments == [])

        // Delete the post
        try await posts.delete(post)

        allPosts = try await posts.list()
        #expect(allPosts.items.count == 0)

        await waitUntil { events.map(\.action) == [.create, .update, .delete] }
        #expect(events.map(\.action) == [.create, .update, .delete])

        try await tags.delete(tag1)
        try await tags.delete(tag2)
        try await tags.delete(tag3)

        // Logout and assert
        await users.logout()
        await #expect(throws: NetworkError.self, performing: {
            // Shouldn't be logged in anymore
            try await users.authRefresh()
        })

        // Auth store should be empty after logout
        #expect(pb.authStore.isValid == false)
        #expect(pb.authStore.token == nil)

        // Login again to delete the user
        user = try await users.login(with: .identity(user.username, password: password))

        #expect(user.username == username)

        // Auth store should now be valid with data (again)
        #expect(pb.authStore.isValid == true)
        #expect(pb.authStore.token?.isEmpty == false)

        // Delete user
        try await users.delete(user)

        // Auth store should be empty after deleting user
        #expect(pb.authStore.isValid == false)
        #expect(pb.authStore.token == nil)
    }
}

/// Realtime events arrive over SSE independently of the HTTP call that caused
/// them, so give them a moment instead of asserting the instant it returns.
@MainActor
private func waitUntil(
    timeout: Duration = .seconds(10),
    _ condition: () -> Bool
) async {
    let clock = ContinuousClock()
    let deadline = clock.now + timeout
    while !condition(), clock.now < deadline {
        try? await Task.sleep(for: .milliseconds(50))
    }
}
