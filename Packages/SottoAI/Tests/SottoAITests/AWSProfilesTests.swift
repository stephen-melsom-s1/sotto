import Foundation
import Testing
@testable import SottoAI

@Test func `finds profile names and skips other sections`() {
    let config = """
        [default]
        region = us-west-2
        [profile work-dev]
        sso_session = corp
        # [profile commented]
        [sso-session corp]
        sso_region = us-east-1
          [ profile "my work" ]  ; note
        [services local]
        [profile work-dev]
        """
    #expect(AWSProfiles.names(in: config) == ["default", "work-dev", "my work"])
    #expect(AWSProfiles.names(in: "[default]\r\n[profile a]\r\n") == ["default", "a"])
}

@Test func `a missing config file has no profiles`() {
    #expect(AWSProfiles.names(configFile: URL(filePath: "/nonexistent/config")).isEmpty)
}
