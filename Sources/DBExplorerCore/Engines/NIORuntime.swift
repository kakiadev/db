import NIOPosix

/// One process-wide event loop group for all NIO database drivers.
/// Creating/destroying a group per connection was both slow and leaky.
enum NIORuntime {
    static let group = MultiThreadedEventLoopGroup(numberOfThreads: 2)
}
