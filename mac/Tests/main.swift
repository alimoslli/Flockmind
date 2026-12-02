import Foundation

// Checks for Plain.swift, run by the build on a Mac: `swiftc Sources/Perch/Plain.swift Tests/main.swift`.
var failed = 0
func expect(_ got: String, _ want: String, _ line: Int = #line) {
    if got == want { print("ok   \(want)") } else { failed += 1; print("FAIL line \(line): got \"\(got)\", want \"\(want)\"") }
}

expect(Plain.say("Refactor auth middleware and add e2e tests"), "Tidy up sign-in middleware and add full checks")
expect(Plain.done("Refactor auth middleware and add e2e tests"), "Tidied up sign-in middleware and add full checks")
expect(Plain.say("Fix the bug in mac/Sources/Perch/Stage.swift"), "Fix the problem")
expect(Plain.done("Fixing the login bug"), "Fixed the sign-in problem")
expect(Plain.done("Writing code"), "Wrote code")
expect(Plain.done("Running a command"), "Ran a command")
expect(Plain.done("Making a picture"), "Made a picture")
expect(Plain.done("Write unit tests for assertOwned"), "Wrote checks")
expect(Plain.done("Look into the slow page"), "Looked into the slow page")
expect(Plain.say("Update README.md"), "Update")
expect(Plain.say("Deploy to production via https://example.com/x"), "Put live to production")
expect(Plain.say("Commit and push to dev"), "Save and send up to dev")
expect(Plain.say("Make it work on iPhone and macOS"), "Make it work on iPhone and macOS")
expect(Plain.say("Spawn 4 subagents for the API migration"), "Spawn 4 helpers for the connection database update")
expect(Plain.ing("make"), "making")
expect(Plain.ing("run"), "running")
expect(Plain.ing("set up"), "setting up")
let long = Plain.say("Investigate why the nightly scheduled report sometimes arrives twice for people in other time zones", max: 40)
expect(String(long.count <= 40), "true")
expect(String(long.hasSuffix(" ") || long.hasSuffix("in")), "false")

print(failed == 0 ? "All plain-words checks pass." : "\(failed) plain-words checks failed.")
exit(failed == 0 ? 0 : 1)
