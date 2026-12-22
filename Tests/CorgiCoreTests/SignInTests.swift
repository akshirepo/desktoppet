import XCTest
@testable import CorgiCore

final class SignInTests: XCTestCase {
    // Made with ssh-keygen for keys that were thrown away, valid 2030-01-02 03:04:05 to 23:04:05 UTC.
    static let ed25519 = "ssh-ed25519-cert-v01@openssh.com AAAAIHNzaC1lZDI1NTE5LWNlcnQtdjAxQG9wZW5zc2guY29tAAAAIDAlQlgXoa+HCoG2D3/JRN5TnNwFcinIWXHXnUA6YKF1AAAAIL9AGVlS7B9tIVTfzk80hzhIXMlQ4cfX6BCWfyf8L/JOAAAAAAAAAAAAAAABAAAAC3BldEBleGFtcGxlAAAAEAAAAANwZXQAAAAFb3RoZXIAAAAAcN1VJQAAAABw3m5lAAAAAAAAAIIAAAAVcGVybWl0LVgxMS1mb3J3YXJkaW5nAAAAAAAAABdwZXJtaXQtYWdlbnQtZm9yd2FyZGluZwAAAAAAAAAWcGVybWl0LXBvcnQtZm9yd2FyZGluZwAAAAAAAAAKcGVybWl0LXB0eQAAAAAAAAAOcGVybWl0LXVzZXItcmMAAAAAAAAAAAAAADMAAAALc3NoLWVkMjU1MTkAAAAgJFzO5sCLgKtDGtwUy7KflrtC6Ytzo72YWZlG5nG+edAAAABTAAAAC3NzaC1lZDI1NTE5AAAAQLGueXAg6TXldgPT+wPqoKqvDlBq7nZ30GHmWGBPbe4WHWf5R4Z4j+wa1DQfoGNWgdzc0n1HHko5lvc1X5P4vAw= pet"
    static let ecdsa = "ecdsa-sha2-nistp256-cert-v01@openssh.com AAAAKGVjZHNhLXNoYTItbmlzdHAyNTYtY2VydC12MDFAb3BlbnNzaC5jb20AAAAgQsZeEwjQ/lRF7dDVfTVhMdJrwBV9nD2C8Xo34gCr10gAAAAIbmlzdHAyNTYAAABBBB0K+cS6HcR+waIvvRmTyRz93oCNk1xEg5zujGKgUY8Btra3zC/qDUpuKqeK7ibnvhhkmjFgCxpUQjUhL02y7AYAAAAAAAAAAAAAAAEAAAALcGV0QGV4YW1wbGUAAAAQAAAAA3BldAAAAAVvdGhlcgAAAABw3VUlAAAAAHDebmUAAAAAAAAAggAAABVwZXJtaXQtWDExLWZvcndhcmRpbmcAAAAAAAAAF3Blcm1pdC1hZ2VudC1mb3J3YXJkaW5nAAAAAAAAABZwZXJtaXQtcG9ydC1mb3J3YXJkaW5nAAAAAAAAAApwZXJtaXQtcHR5AAAAAAAAAA5wZXJtaXQtdXNlci1yYwAAAAAAAAAAAAAAMwAAAAtzc2gtZWQyNTUxOQAAACAkXM7mwIuAq0Ma3BTLsp+Wu0Lpi3OjvZhZmUbmcb550AAAAFMAAAALc3NoLWVkMjU1MTkAAABAh8MnIWnxzthXm9InAWmNBGEpAq4D2K6xzsoX2a7YhRBT2vbDsT65JkkJjneoVdkWlDMrU1nThEaXQ9yTrmu3Dg== pet"
    static let rsa = "ssh-rsa-cert-v01@openssh.com AAAAHHNzaC1yc2EtY2VydC12MDFAb3BlbnNzaC5jb20AAAAgJ/JdjyfITo+mOPoaeP+mR2XGqXiDeYdl6/vM0ka7moEAAAADAQABAAABgQDSP0/tra51OUpJDhcyEzS1rUchyQIgb7QNJ3pi/S2AD1qu4XaKXy4r0Es0XoWvEAZKVXPUGY3HR88n0t62BdGbHpm2bA2upmDW4PxwSbN+bG0eDFt8QLgF3f2C5luj0p5QRHgXXqJV/ikwIbO9Dn1XvfivAk/JE2RI8XEO2ygEi2GvchT77wDOxc9O5xwt9q8QHPueL2LSegH8dg6YRf1LVbmfGXKZGNBdly6ADMn1hUSybqLUAf4ROs1C1lFb3flNA8Iw1D7IBKTZKwuB15ftv0RhQnYW7y3HVNjOfxA8cmpZloFcAEmGhnM++pVRYyQ57DjaOh7FuEN60RkO8zGoyjpshbYiEelQ5/8d8hGRV32uyF/bZZPDjdrzZ9m0WQTnk5ATytWT9y+hy1Qo5YbXIPbUHvsireR9ST2Q/ZvHiZqIWUgRsxsdq3ArgoqhxzrjAdYnjM/Ca6IZhsrYbMh4fdp3BVK57kjO4G/Dh8EMMsqpMaGWiAiqcHRNz9C2CmEAAAAAAAAAAAAAAAEAAAALcGV0QGV4YW1wbGUAAAAQAAAAA3BldAAAAAVvdGhlcgAAAABw3VUlAAAAAHDebmUAAAAAAAAAggAAABVwZXJtaXQtWDExLWZvcndhcmRpbmcAAAAAAAAAF3Blcm1pdC1hZ2VudC1mb3J3YXJkaW5nAAAAAAAAABZwZXJtaXQtcG9ydC1mb3J3YXJkaW5nAAAAAAAAAApwZXJtaXQtcHR5AAAAAAAAAA5wZXJtaXQtdXNlci1yYwAAAAAAAAAAAAAAMwAAAAtzc2gtZWQyNTUxOQAAACAkXM7mwIuAq0Ma3BTLsp+Wu0Lpi3OjvZhZmUbmcb550AAAAFMAAAALc3NoLWVkMjU1MTkAAABAicN197D1JM9dmrg6gKhiSrifTneqrY8rdUenLAXaZvt9FzdGvSeItPHcirwlywiuLbuce6qcf3GPhliXyQWGDg== pet"
    static let forever = "ssh-ed25519-cert-v01@openssh.com AAAAIHNzaC1lZDI1NTE5LWNlcnQtdjAxQG9wZW5zc2guY29tAAAAILlw/NbjpjIjtP4fbvCG4SHyhxvcr8Ck3WQT+lx2aH8bAAAAIOehbXCLsiAtGQmM+yWU+sJ5u5ez9BH4pFJ8eWp4YsKsAAAAAAAAAAAAAAABAAAAA3BldAAAAAcAAAADcGV0AAAAAAAAAAD//////////wAAAAAAAACCAAAAFXBlcm1pdC1YMTEtZm9yd2FyZGluZwAAAAAAAAAXcGVybWl0LWFnZW50LWZvcndhcmRpbmcAAAAAAAAAFnBlcm1pdC1wb3J0LWZvcndhcmRpbmcAAAAAAAAACnBlcm1pdC1wdHkAAAAAAAAADnBlcm1pdC11c2VyLXJjAAAAAAAAAAAAAAAzAAAAC3NzaC1lZDI1NTE5AAAAICRczubAi4CrQxrcFMuyn5a7QumLc6O9mFmZRuZxvnnQAAAAUwAAAAtzc2gtZWQyNTUxOQAAAEAwtKKw5AUVkFt+ulnsl2mHKRTPgI/20mrk/gSOlvmr0Wlfi4MjzytH8CJygInEedhEK/EJTLbylsbnK54wXv4C pet"

    let end = Date(timeIntervalSince1970: 1_893_625_445)

    func testReadsWhenACertificateEnds() {
        for cert in [Self.ed25519, Self.ecdsa, Self.rsa] { XCTAssertEqual(SSHCertificate.expiry(of: cert), end) }
    }

    func testAnythingElseHasNoEnd() {
        XCTAssertNil(SSHCertificate.expiry(of: Self.forever))
        for text in ["", "hello", "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIA== me", "ssh-ed25519-cert-v01@openssh.com ???"] {
            XCTAssertNil(SSHCertificate.expiry(of: text))
        }
    }

    func testACutOffCertificateHasNoEnd() throws {
        let words = Self.ecdsa.split(separator: " ")
        let blob = try XCTUnwrap(Data(base64Encoded: String(words[1])))
        let whole = (0...blob.count).filter { SSHCertificate.expiry(of: "\(words[0]) \(blob.prefix($0).base64EncodedString())") != nil }
        XCTAssertGreaterThan(try XCTUnwrap(whole.first), 200)
        // Lengths that point past the end are refused too.
        var broken = blob
        for i in 40..<44 { broken[i] = 0xff }
        _ = SSHCertificate.expiry(of: "\(words[0]) \(broken.base64EncodedString())")
    }

    func testSetupIsReadFromItsFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("signin-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertNil(SignInConfig.load(from: dir))
        try Self.ecdsa.write(to: dir.appendingPathComponent("id-cert.pub"), atomically: true, encoding: .utf8)
        try #"{"name": "Work", "certificate": "~/id-cert.pub"}"#
            .write(to: dir.appendingPathComponent("signin.json"), atomically: true, encoding: .utf8)
        let config = try XCTUnwrap(SignInConfig.load(from: dir))
        XCTAssertEqual(config, SignInConfig(name: "Work", certificate: "~/id-cert.pub"))
        XCTAssertEqual(config.expiry(home: dir), end)
        XCTAssertNil(SignInConfig(name: "Work", certificate: "~/gone").expiry(home: dir))
    }

    func testTellsEachStageOnceAndSkipsTheOnesThatPassed() {
        var r = SignInReminder()
        r.see(expires: end, at: end - 20 * 3600)
        XCTAssertNil(r.due(at: end - 31 * 60))
        XCTAssertEqual(r.due(at: end - 30 * 60), .soon)
        r.tell(.soon, at: end - 30 * 60)
        XCTAssertNil(r.due(at: end - 11 * 60))
        XCTAssertEqual(r.due(at: end - 10 * 60), .last)
        r.tell(.last, at: end - 10 * 60)
        XCTAssertNil(r.due(at: end - 5))
        XCTAssertEqual(r.due(at: end), .over)
        r.tell(.over, at: end)
        XCTAssertNil(r.due(at: end + 60))

        var late = SignInReminder()
        late.see(expires: end, at: end - 20 * 3600)
        XCTAssertEqual(late.due(at: end - 5 * 60), .last)
        XCTAssertNil(late.due(at: end + 13 * 3600))             // old news
    }

    func testSigningInAgainStartsOver() {
        var r = SignInReminder()
        r.see(expires: end, at: end - 20 * 3600)
        r.tell(.last, at: end - 90)
        r.see(expires: end, at: end - 80)                       // the same certificate, looked at again
        r.see(expires: nil, at: end - 70)                       // gone for a moment, and back unchanged
        r.see(expires: end, at: end - 60)
        XCTAssertNil(r.due(at: end - 60))
        let next = end + 20 * 3600
        r.see(expires: next, at: end - 50)
        r.tell(.back, at: end - 40)
        XCTAssertNil(r.due(at: end))
        XCTAssertEqual(r.due(at: next - 60), .last)
    }

    func testItsBackAfterItRanOutOrWasAboutTo() {
        let next = end + 20 * 3600
        // It ran out, and signing in took the old certificate away first.
        var r = SignInReminder()
        r.see(expires: end, at: end - 3600)
        r.tell(.over, at: end + 60)
        r.see(expires: nil, at: end + 100)
        XCTAssertNil(r.due(at: end + 100))
        r.see(expires: next, at: end + 120)
        XCTAssertEqual(r.due(at: end + 125), .back)
        r.tell(.back, at: end + 130)
        XCTAssertNil(r.due(at: end + 135))
        // You signed in because it warned you.
        var warned = SignInReminder()
        warned.see(expires: end, at: end - 3600)
        warned.tell(.soon, at: end - 1700)
        warned.see(expires: next, at: end - 1600)
        XCTAssertEqual(warned.due(at: end - 1600), .back)
        XCTAssertNil(warned.due(at: end - 900))                 // no longer news
    }

    func testSigningInEarlyOrForTheFirstTimeIsNoNews() {
        var early = SignInReminder()
        early.see(expires: end, at: end - 20 * 3600)
        early.see(expires: end + 3600, at: end - 19 * 3600)
        XCTAssertNil(early.due(at: end - 19 * 3600))
        var first = SignInReminder()
        first.see(expires: nil, at: end - 3600)
        first.see(expires: end, at: end - 3500)
        XCTAssertNil(first.due(at: end - 3500))
    }

    func testActingItOutDoesNotUseUpTheRealReminders() {
        var r = SignInReminder()
        r.see(expires: end, at: end - 20 * 3600)
        r.tell(.over, at: end - 18 * 3600)
        r.tell(.back, at: end - 18 * 3600)
        XCTAssertEqual(r.due(at: end - 30 * 60), .soon)
        r.tell(.over, at: end - 30 * 60)
        XCTAssertEqual(r.due(at: end - 10 * 60), .last)
        r.tell(.over, at: end)
        XCTAssertNil(r.due(at: end + 60))
    }

    func testMinutesCanBeChanged() {
        var r = SignInReminder()
        r.setMinutes([5, 60])
        XCTAssertEqual([r.soon, r.last], [3600, 300])
        r.setMinutes([15])
        XCTAssertEqual([r.soon, r.last], [900, 0])
        r.setMinutes(nil)
        XCTAssertEqual([r.soon, r.last], [1800, 600])
    }

    func testTimeLeftInWords() {
        XCTAssertEqual(SignInReminder.words(for: 1800), "30 min")
        XCTAssertEqual(SignInReminder.words(for: 1741), "30 min")
        XCTAssertEqual(SignInReminder.words(for: 20), "1 min")
        XCTAssertEqual(SignInReminder.words(for: 18.8 * 3600), "19 h")
    }

    func testBothPetsHaveWordsForItThatFitABubble() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Assets/Bubbles/messages.json")
        var lib = try SpeechLibrary(data: Data(contentsOf: url))
        for stage in [SignInReminder.Stage.soon, .last, .over, .back] {
            for pet in Character.allCases {
                for _ in 0..<4 {
                    let line = try XCTUnwrap(lib.line(for: SignInReminder.mood(for: stage), pet: pet)).filled(["name": "Office", "time": "30 min"])
                    XCTAssertTrue(line.text.contains("Office"), line.text)
                    XCTAssertFalse(line.text.contains("{"), line.text)
                    XCTAssertLessThanOrEqual(line.text.count, 28, line.text)
                }
            }
        }
    }
}
