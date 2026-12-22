public struct PromptTemplate: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var name: String
    public var instructions: String

    public init(id: String, name: String, instructions: String) {
        self.id = id
        self.name = name
        self.instructions = instructions
    }

    public static let builtIn = [
        PromptTemplate(id: "summary", name: "Summary", instructions: """
            Summarize the transcript. Start with two or three sentences on what it was about and what came of it. Then \
            list the main points and any decisions as short bullets, naming who said or decided something where it \
            matters. Leave out small talk.
            """),
        PromptTemplate(id: "action-items", name: "Action items", instructions: """
            List the action items people agreed to or were asked to do, one bullet each: the task, who owns it, and the \
            due date if one was given. Write "no owner" where nobody took it on. Don't turn suggestions or passing ideas \
            into tasks. If there are no action items, say so in one sentence.
            """),
        PromptTemplate(id: "follow-up-email", name: "Follow-up email", instructions: """
            Write a short follow-up email to the people in the transcript: a subject line, a one-sentence opening, the \
            decisions made, and the next steps with their owners. Keep it friendly and plain, and ready to send. Reply \
            with only the email.
            """),
    ]
}
