import Foundation
import IOKit
import IOKit.hid

@MainActor
final class USBReceiver {
    nonisolated static let vendorID = 0x2ca3
    nonisolated static let productID = 0x4011

    private var manager: IOHIDManager?
    private var down: [IOHIDElementCookie: TimeInterval] = [:]
    private var lastPress = -1.0
    private let update: (String) -> Void
    private let press: () -> Void

    init(update: @escaping (String) -> Void, press: @escaping () -> Void) {
        self.update = update
        self.press = press
    }

    static var hasPermission: Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    static func requestPermission() {
        _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }

    /// Lightweight IORegistry check (requires no Input Monitoring permission) to detect if
    /// the DJI USB receiver is currently plugged in for Auto connection mode.
    static func isDevicePresent() -> Bool {
        guard let matching = IOServiceMatching("IOUSBHostDevice") else { return false }
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iter) == KERN_SUCCESS else {
            return false
        }
        defer { IOObjectRelease(iter) }
        while case let service = IOIteratorNext(iter), service != 0 {
            defer { IOObjectRelease(service) }
            let vid = IORegistryEntryCreateCFProperty(service, "idVendor" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int
            let pid = IORegistryEntryCreateCFProperty(service, "idProduct" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int
            if vid == vendorID && pid == productID {
                return true
            }
        }
        return false
    }

    func start() -> Bool {
        guard Self.hasPermission else {
            update("监听接收器需要「输入监控」权限")
            return false
        }
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(manager, [
            kIOHIDVendorIDKey: 0x2ca3, kIOHIDProductIDKey: 0x4011,
            kIOHIDPrimaryUsagePageKey: 0x0c, kIOHIDPrimaryUsageKey: 1
        ] as CFDictionary)
        IOHIDManagerSetInputValueMatchingMultiple(manager, [
            [kIOHIDElementUsagePageKey: 0x0c, kIOHIDElementUsageKey: 0xe9],
            [kIOHIDElementUsagePageKey: 0x0c, kIOHIDElementUsageKey: 0xea]
        ] as CFArray)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterInputValueCallback(manager, { context, result, _, value in
            guard let context, result == kIOReturnSuccess else { return }
            let monitor = Unmanaged<USBReceiver>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.handle(value) }
        }, context)
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, result, _, _ in
            guard let context, result == kIOReturnSuccess else { return }
            let monitor = Unmanaged<USBReceiver>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.update("USB 接收器已连接，正在监听配对键") }
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, _ in
            guard let context else { return }
            let monitor = Unmanaged<USBReceiver>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated {
                monitor.down.removeAll()
                monitor.update("等待 DJI USB 接收器")
            }
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        guard result == kIOReturnSuccess else {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            update("打开接收器失败（\(String(UInt32(bitPattern: result), radix: 16))）")
            return false
        }
        self.manager = manager
        update("等待 DJI USB 接收器")
        return true
    }

    func stop() {
        guard let manager else { return }
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        self.manager = nil
        down.removeAll()
    }

    private func handle(_ value: IOHIDValue) {
        let element = IOHIDValueGetElement(value)
        let cookie = IOHIDElementGetCookie(element)
        let now = ProcessInfo.processInfo.systemUptime
        if IOHIDValueGetIntegerValue(value) != 0 {
            if down[cookie] == nil { down[cookie] = now }
            return
        }
        guard let started = down.removeValue(forKey: cookie), now - started < 0.8,
              now - lastPress >= 0.18 else { return }
        lastPress = now
        press()
    }
}
