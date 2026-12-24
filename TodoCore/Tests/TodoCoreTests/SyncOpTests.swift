@testable import TodoCore
import XCTest

final class SyncOpTests: XCTestCase {
    private let fixedUTC = Date(timeIntervalSince1970: 1_798_099_200) // 2026-12-24T08:00:00Z

    private func sampleTask() -> TaskItem {
        TaskItem(
            id: "t1", listId: "l1", title: "买牛奶", notes: "两盒",
            completedAt: nil, dueDate: fixedUTC, importance: 1,
            reminderAt: fixedUTC.addingTimeInterval(3600),
            recurrence: Recurrence(type: .weekly, interval: 2, intervalType: "weeks", daysOfWeek: [1, 3, 5]),
            myDayDate: "2026-12-24", myDayPosition: nil, position: "V", source: "manual",
            createdAt: fixedUTC, updatedAt: fixedUTC, deletedAt: nil
        )
    }

    private func sampleList() -> TaskList {
        TaskList(id: "l1", name: "工作", icon: "💼", themeColor: "green", themeBackground: "mountain",
                 position: "V", sortOrder: .due, sortDirection: .desc, showCompleted: false, isDefault: true,
                 groupId: "g1", createdAt: fixedUTC, updatedAt: fixedUTC, deletedAt: nil)
    }

    private func sampleStep() -> Step {
        Step(id: "s1", taskId: "t1", title: "第一步", completed: true, position: "W",
             createdAt: fixedUTC, deletedAt: nil)
    }

    private func sampleGroup() -> ListGroup {
        ListGroup(id: "g1", name: "分组", position: "V", collapsed: true,
                  createdAt: fixedUTC, updatedAt: fixedUTC, deletedAt: nil)
    }

    func testWireStampFormatAndRoundTrip() {
        XCTAssertEqual(DateCodec.wireStamp(fixedUTC), "2026-12-24T08:00:00.000Z")
        let parsed = DateCodec.date(fromWireStamp: "2026-12-24T08:00:00.000Z")
        XCTAssertEqual(parsed?.timeIntervalSince1970 ?? 0, fixedUTC.timeIntervalSince1970, accuracy: 0.001)
        let noFraction = DateCodec.date(fromWireStamp: "2026-12-24T08:00:00Z")
        XCTAssertEqual(noFraction?.timeIntervalSince1970 ?? 0, fixedUTC.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertNil(DateCodec.date(fromWireStamp: nil))
        XCTAssertNil(DateCodec.date(fromWireStamp: ""))
        XCTAssertNil(DateCodec.date(fromWireStamp: "garbage"))
    }

    func testFieldsCoverWhitelistExactly() {
        XCTAssertEqual(Set(WireMapping.fields(of: sampleList()).keys), WireMapping.fields(for: .list))
        XCTAssertEqual(Set(WireMapping.fields(of: sampleGroup()).keys), WireMapping.fields(for: .listGroup))
        XCTAssertEqual(Set(WireMapping.fields(of: sampleTask()).keys), WireMapping.fields(for: .task))
        XCTAssertEqual(Set(WireMapping.fields(of: sampleStep()).keys), WireMapping.fields(for: .step))
    }

    func testTaskFieldsEncodeCanonicalValues() {
        let f = WireMapping.fields(of: sampleTask())
        XCTAssertEqual(f["title"], .string("买牛奶"))
        XCTAssertEqual(f["completedAt"], .null)
        XCTAssertEqual(f["reminderAt"], .string("2026-12-24T09:00:00.000Z"))
        XCTAssertEqual(f["createdAt"], .string("2026-12-24T08:00:00.000Z"))
        XCTAssertEqual(f["dueDate"], .string(DateCodec.day(fixedUTC)))
        XCTAssertEqual(f["importance"], .int(1))
        XCTAssertEqual(f["myDayDate"], .string("2026-12-24"))
        XCTAssertEqual(f["myDayPosition"], .null)
        XCTAssertEqual(f["recurrence"], .object([
            "type": .string("weekly"),
            "interval": .int(2),
            "intervalType": .string("weeks"),
            "daysOfWeek": .array([.int(1), .int(3), .int(5)]),
        ]))
    }

    func testChangedFieldsReturnsOnlyDifferences() {
        var old = WireMapping.fields(of: sampleTask())
        var new = old
        new["title"] = .string("买咖啡")
        new["notes"] = .string("两盒")
        XCTAssertEqual(WireMapping.changedFields(old: old, new: new), ["title": .string("买咖啡")])

        old["completedAt"] = .null
        new = old
        new["completedAt"] = .string("2026-12-24T10:00:00.000Z")
        new["dueDate"] = .null
        XCTAssertEqual(WireMapping.changedFields(old: old, new: new), [
            "completedAt": .string("2026-12-24T10:00:00.000Z"),
            "dueDate": .null,
        ])

        // Missing key in old counts as a change; identical dict yields empty.
        XCTAssertEqual(WireMapping.changedFields(old: [:], new: ["a": .int(1)]), ["a": .int(1)])
        XCTAssertTrue(WireMapping.changedFields(old: new, new: new).isEmpty)
    }

    func testWireOpRoundTripIsDeterministic() {
        let op = WireOp(opId: "devA:1", entity: "task", entityId: "t1",
                        stamp: "0000000001000.00000.devA",
                        fields: ["title": .string("A"), "completedAt": .null, "importance": .int(1)])
        let encoded = op.encoded()
        XCTAssertEqual(encoded, #"{"entity":"task","entityId":"t1","fields":{"completedAt":null,"importance":1,"title":"A"},"opId":"devA:1","stamp":"0000000001000.00000.devA"}"#)
        XCTAssertEqual(JSONCoding.decode(WireOp.self, from: encoded), op)
        XCTAssertEqual(op.encoded(), encoded)
    }

    func testSequencedOpParsesServerJSON() throws {
        let json: [String: Any] = [
            "seq": 7,
            "opId": "devA:2",
            "entity": "task",
            "entityId": "t1",
            "stamp": "0000000001000.00000.devA",
            "fields": [
                "title": "A",
                "completedAt": NSNull(),
                "recurrence": [
                    "type": "daily", "interval": 1, "intervalType": "", "daysOfWeek": [1, 2],
                ],
            ],
        ]
        let op = try XCTUnwrap(SequencedOp(jsonObject: json))
        XCTAssertEqual(op.seq, 7)
        XCTAssertEqual(op.op.fields["title"], .string("A"))
        XCTAssertEqual(op.op.fields["completedAt"], .null)
        XCTAssertEqual(op.op.fields["recurrence"]?.objectValue?["type"], .string("daily"))
        XCTAssertNil(SequencedOp(jsonObject: ["opId": "x"]))
    }

    func testColumnWhitelistCoversAllFieldsAndRejectsUnknown() {
        for entity in SyncEntity.allCases {
            for field in WireMapping.fields(for: entity) {
                let bindings = WireMapping.sqlBindings(entity: entity, field: field, value: .null)
                XCTAssertFalse(bindings.isEmpty, "sqlBindings missing for \(entity).\(field)")
                if entity == .task && field == "recurrence" {
                    XCTAssertNil(WireMapping.column(for: entity, field: field))
                    XCTAssertEqual(bindings.map(\.column), WireMapping.recurrenceColumns)
                } else {
                    XCTAssertNotNil(WireMapping.column(for: entity, field: field), "column missing for \(entity).\(field)")
                }
                XCTAssertEqual(bindings.count == 1, !(entity == .task && field == "recurrence"))
            }
        }
        XCTAssertNil(WireMapping.column(for: .task, field: "title; DROP TABLE tasks"))
        XCTAssertTrue(WireMapping.sqlBindings(entity: .task, field: "evil", value: .string("x")).isEmpty)
    }

    func testSQLBindingsConvertValuesPerEntity() {
        // list
        var bindings = WireMapping.sqlBindings(entity: .list, field: "deletedAt",
                                               value: .string("2026-12-24T08:00:00.000Z"))
        XCTAssertEqual(bindings.first?.column, "deleted_at")
        let deletedStamp = bindings.first?.value as? String
        XCTAssertEqual(deletedStamp.flatMap(DateCodec.date(fromStamp:))?.timeIntervalSince1970 ?? 0,
                       fixedUTC.timeIntervalSince1970, accuracy: 0.001)
        bindings = WireMapping.sqlBindings(entity: .list, field: "showCompleted", value: .bool(false))
        XCTAssertEqual(bindings.first?.value as? Bool, false)
        bindings = WireMapping.sqlBindings(entity: .list, field: "groupId", value: .null)
        XCTAssertNil(bindings.first?.value)

        // task
        XCTAssertNil(WireMapping.sqlBindings(entity: .task, field: "completedAt", value: .null).first?.value)
        bindings = WireMapping.sqlBindings(entity: .task, field: "dueDate", value: .string("2026-12-25"))
        XCTAssertEqual(bindings.first?.value as? String, "2026-12-25")
        bindings = WireMapping.sqlBindings(entity: .task, field: "importance", value: .int(1))
        XCTAssertEqual(bindings.first?.value as? Int, 1)
        bindings = WireMapping.sqlBindings(entity: .task, field: "recurrence", value: .object([
            "type": .string("monthly"), "interval": .int(3), "intervalType": .string("months"),
            "daysOfWeek": .array([.int(2), .int(4)]),
        ]))
        XCTAssertEqual(bindings.map(\.column), WireMapping.recurrenceColumns)
        XCTAssertEqual(bindings[0].value as? String, "monthly")
        XCTAssertEqual(bindings[1].value as? Int, 3)
        XCTAssertEqual(bindings[2].value as? String, "months")
        XCTAssertEqual(bindings[3].value as? String, "2,4")

        // step
        bindings = WireMapping.sqlBindings(entity: .step, field: "completed", value: .bool(true))
        XCTAssertEqual(bindings.first?.value as? Bool, true)
        bindings = WireMapping.sqlBindings(entity: .step, field: "taskId", value: .string("t1"))
        XCTAssertEqual(bindings.first?.value as? String, "t1")
    }
}
