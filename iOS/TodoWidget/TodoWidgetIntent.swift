import AppIntents
import WidgetKit

struct WidgetListEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "列表")
    }

    static var defaultQuery = WidgetListQuery()

    var id: String
    var title: String
    var emoji: String?
    var symbolName: String?

    var displayRepresentation: DisplayRepresentation {
        let titleText = emoji.map { "\($0) \(title)" } ?? title
        if let symbolName {
            return DisplayRepresentation(
                title: "\(titleText)",
                image: DisplayRepresentation.Image(systemName: symbolName)
            )
        }
        return DisplayRepresentation(title: "\(titleText)")
    }

    init(selection: WidgetSelection) {
        self.id = selection.id
        self.title = selection.title
        self.emoji = selection.emoji
        self.symbolName = selection.symbolName
    }
}

struct WidgetListQuery: EntityQuery {
    func entities(for identifiers: [WidgetListEntity.ID]) async throws -> [WidgetListEntity] {
        let wanted = Set(identifiers)
        return TodoWidgetLoader.selectionChoices()
            .filter { wanted.contains($0.id) }
            .map(WidgetListEntity.init(selection:))
    }

    func suggestedEntities() async throws -> [WidgetListEntity] {
        TodoWidgetLoader.selectionChoices().map(WidgetListEntity.init(selection:))
    }

    func defaultResult() async -> WidgetListEntity? {
        TodoWidgetLoader.selectionChoices().first.map(WidgetListEntity.init(selection:))
    }
}

struct TodoWidgetConfigurationIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "选择列表"
    static var description: IntentDescription = IntentDescription("选择小组件要展示的列表")

    @Parameter(title: "列表名称")
    var list: WidgetListEntity?

    init() {}

    init(list: WidgetListEntity?) {
        self.list = list
    }
}
