import Testing
@testable import MacUpdaterCore

@Suite("Operation coordinator")
struct OperationCoordinatorTests {
    @Test func collidingWritesRunOneAtATimeInArrivalOrder() async {
        let coordinator = OperationCoordinator()
        let probe = OperationProbe()
        let releaseFirst = AsyncLatch()

        let first = Task {
            await coordinator.withWrite(label: "first") {
                await probe.begin("first")
                await releaseFirst.wait()
                await probe.end("first")
            }
        }
        await probe.waitUntilStarted("first")

        let second = Task {
            await coordinator.withWrite(label: "second") {
                await probe.begin("second")
                await probe.end("second")
            }
        }

        let waiting = await waitForArrival("second", in: coordinator, probe: probe, access: .write)
        #expect(waiting.activeWrite == "first")
        #expect(waiting.queuedWrites == 1)
        await releaseFirst.open()
        await first.value
        await second.value

        #expect(await probe.maximumActiveCount == 1)
        #expect(await probe.events == ["begin:first", "end:first", "begin:second", "end:second"])
    }

    @Test func readsMayOverlapButAQueuedWriteWaitsForEveryReader() async {
        let coordinator = OperationCoordinator()
        let probe = OperationProbe()
        let releaseFirst = AsyncLatch()
        let releaseSecond = AsyncLatch()

        let firstRead = Task {
            await coordinator.withRead(label: "read-1") {
                await probe.begin("read-1")
                await releaseFirst.wait()
                await probe.end("read-1")
            }
        }
        await probe.waitUntilStarted("read-1")

        let secondRead = Task {
            await coordinator.withRead(label: "read-2") {
                await probe.begin("read-2")
                await releaseSecond.wait()
                await probe.end("read-2")
            }
        }
        let reading = await waitForArrival("read-2", in: coordinator, probe: probe, access: .read)
        #expect(reading.activeReads == 2)
        #expect(reading.queuedReads == 0)

        let write = Task {
            await coordinator.withWrite(label: "write") {
                await probe.begin("write")
                await probe.end("write")
            }
        }

        let waiting = await waitForArrival("write", in: coordinator, probe: probe, access: .write)
        #expect(waiting.activeWrite == nil)
        #expect(waiting.queuedWrites == 1)
        await releaseFirst.open()
        await firstRead.value
        await probe.waitUntilStarted("read-2")
        let stillWaiting = await coordinator.snapshot()
        #expect(stillWaiting.activeReads == 1)
        #expect(stillWaiting.activeWrite == nil)
        #expect(stillWaiting.queuedWrites == 1)
        await releaseSecond.open()
        await secondRead.value
        await write.value

        #expect(await probe.maximumActiveCount == 2)
        let events = await probe.events
        let writeStart = events.firstIndex(of: "begin:write")
        let lastReadEnd = ["end:read-1", "end:read-2"].compactMap(events.firstIndex(of:)).max()
        #expect(writeStart != nil)
        #expect(lastReadEnd != nil)
        if let writeStart, let lastReadEnd {
            #expect(lastReadEnd < writeStart)
        }
    }

    private func waitForArrival(_ label: String, in coordinator: OperationCoordinator, probe: OperationProbe,
                                access: OperationCoordinator.Access) async -> OperationCoordinator.Snapshot {
        while true {
            let started = await probe.hasStarted(label)
            let snapshot = await coordinator.snapshot()
            let queued = access == .read ? snapshot.queuedReads : snapshot.queuedWrites
            if started || queued > 0 { return snapshot }
            await Task.yield()
        }
    }
}

private actor OperationProbe {
    private(set) var events: [String] = []
    private(set) var maximumActiveCount = 0
    private var activeCount = 0

    func begin(_ label: String) {
        activeCount += 1
        maximumActiveCount = max(maximumActiveCount, activeCount)
        events.append("begin:\(label)")
    }

    func end(_ label: String) {
        events.append("end:\(label)")
        activeCount -= 1
    }

    func hasStarted(_ label: String) -> Bool {
        events.contains("begin:\(label)")
    }

    func waitUntilStarted(_ label: String) async {
        while !hasStarted(label) {
            await Task.yield()
        }
    }
}
