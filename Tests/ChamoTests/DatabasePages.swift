import AppKit

// SQL and NoSQL practice pages with real tables. Names end in the correct option numbers.
// The SQL answers were checked by running the queries in SQLite.

enum Block {
    case text(String), code([String]), table([String], [[String]]), gap(CGFloat)
    case option(String, [Block])      // label, content
}

/// Lays blocks out from top to bottom, like a quiz site does.
func flow(_ name: String, _ blocks: [Block], zoom: CGFloat = 1, header: String? = "Question 4") -> Page {
    var items: [T] = [], lines: [(CGPoint, CGPoint)] = []
    let size = 30 * zoom, row = 50 * zoom
    var y: CGFloat = 220
    func place(_ b: Block, _ x: CGFloat) {
        switch b {
        case .gap(let g): y += g * zoom
        case .text(let s): items.append(T(s: s, x: x, y: y, e: .keep, size: size)); y += 62 * zoom
        case .code(let ls):
            for l in ls { items.append(T(s: l, x: x, y: y, e: .keep, size: size * 0.9, mono: true)); y += 42 * zoom }
            y += 22 * zoom
        case .table(let head, let rows):
            let all = [head] + rows
            let widths = head.indices.map { c in CGFloat(all.map { $0[c].count }.max()!) * 18 * zoom + 44 * zoom }
            let top = y, right = x + widths.reduce(0, +)
            for r in all {
                var cx = x
                lines.append((CGPoint(x: x, y: y), CGPoint(x: right, y: y)))
                for (c, v) in r.enumerated() {
                    items.append(T(s: v, x: cx + 16 * zoom, y: y + 7 * zoom, e: .keep, size: size * 0.9)); cx += widths[c]
                }
                y += row
            }
            lines.append((CGPoint(x: x, y: y), CGPoint(x: right, y: y)))
            var cx = x
            for w in [0] + widths { cx += w; lines.append((CGPoint(x: cx, y: top), CGPoint(x: cx, y: y))) }
            y += 26 * zoom
        case .option(let label, let content):
            if case .text(let s)? = content.first, content.count == 1 {
                items.append(T(s: label.isEmpty ? s : "\(label) \(s)", x: x + 40 * zoom, y: y, e: .keep, size: size)); y += 62 * zoom
            } else {
                items.append(T(s: label, x: x + 40 * zoom, y: y, e: .keep, size: size))
                for c in content { place(c, x + 100 * zoom) }
            }
        }
    }
    if let header { items.append(T(s: header, x: 700, y: 140, e: .keep, size: 28)) }
    for b in blocks { place(b, 700) }
    if y > 1790 { fatalError("\(name) is too tall: \(y)") }
    return Page(name: name, items: chrome + items, draw: { c, h in
        c.setLineWidth(2)
        for (a, b) in lines { c.move(to: CGPoint(x: a.x, y: h - a.y)); c.addLine(to: CGPoint(x: b.x, y: h - b.y)) }
        c.strokePath()
    })
}

func opts(_ o: [String], _ f: (Int) -> String) -> [Block] { o.enumerated().map { .option(f($0.offset), [.text($0.element)]) } }
func upper(_ i: Int) -> String { ["A.", "B.", "C.", "D.", "E.", "F."][i] }
func lower(_ i: Int) -> String { ["a)", "b)", "c)", "d)", "e)", "f)"][i] }
func none(_ i: Int) -> String { "" }

let emp = Block.table(["id", "name", "dept_id", "salary"], [["1", "Ana", "10", "5000"], ["2", "Ben", "20", "4000"],
    ["3", "Cy", "10", "7000"], ["4", "Dee", "NULL", "4500"], ["5", "Eli", "30", "6000"]])
let dept = Block.table(["id", "name"], [["10", "Sales"], ["20", "HR"], ["40", "Legal"]])
let orders = Block.table(["id", "customer", "amount"], [["1", "Ana", "50"], ["2", "Ben", "20"], ["3", "Ana", "30"], ["4", "Cy", "90"], ["5", "Ben", "40"]])
let staff = Block.table(["id", "name", "manager_id", "salary"], [["1", "Ana", "NULL", "9000"], ["2", "Ben", "1", "9500"],
    ["3", "Cy", "1", "4000"], ["4", "Dee", "2", "9700"], ["5", "Eli", "3", "3000"]])
let sums = { (r: [[String]]) in Block.table(["customer", "total"], r) }

let databasePages: [Page] = [
    flow("sql-left-join-2", [.text("Given tables emp and dept:"), emp, dept, .text("What does this query return?"),
        .code(["SELECT COUNT(*) FROM emp e", "LEFT JOIN dept d ON e.dept_id = d.id", "WHERE d.name <> 'Sales';"])] + opts(["3", "1", "2", "5"], upper)),
    flow("sql-count-null-2", [.text("Table emp:"), emp, .text("What does this query return?"),
        .code(["SELECT COUNT(dept_id), COUNT(*) FROM emp;"])] + opts(["5, 5", "4, 5", "4, 4", "3, 5"], upper)),
    flow("sql-not-in-null-3", [.text("Given tables emp and dept:"), emp, dept, .text("Which names does this query return?"),
        .code(["SELECT name FROM dept", "WHERE id NOT IN (SELECT dept_id FROM emp);"])] + opts(["Legal", "HR", "No rows", "Sales and HR"], lower)),
    flow("sql-rank-4", [.text("Table scores:"), .table(["name", "score"], [["Ana", "90"], ["Ben", "85"], ["Cy", "85"], ["Dee", "70"]]),
        .code(["SELECT name, RANK() OVER (ORDER BY score DESC) AS r,", "       DENSE_RANK() OVER (ORDER BY score DESC) AS d", "FROM scores;"]),
        .text("What are r and d for Dee?")] + opts(["3 and 3", "4 and 4", "3 and 4", "4 and 3"], { "\($0 + 1):" })),
    flow("sql-table-options-2", [.text("Table orders:"), orders,
        .code(["SELECT customer, SUM(amount) AS total FROM orders", "GROUP BY customer HAVING SUM(amount) > 60 ORDER BY total DESC;"]),
        .text("Which result does the query return?"),
        .option("A.", [sums([["Ana", "80"], ["Cy", "90"]])]), .option("B.", [sums([["Cy", "90"], ["Ana", "80"]])]),
        .option("C.", [sums([["Cy", "90"], ["Ana", "80"], ["Ben", "60"]])]), .option("D.", [sums([["Cy", "90"]])])], zoom: 0.85),
    flow("sql-self-join-4", [.text("Table staff:"), staff, .code(["SELECT s.name FROM staff s", "JOIN staff m ON s.manager_id = m.id", "WHERE s.salary > m.salary;"]),
        .text("Which names are returned?")] + opts(["Ben", "Dee", "Ana, Ben and Dee", "Ben and Dee"], upper)),
    flow("sql-pick-query-3", [.text("Several people may tie for the top salary."), .text("Which query returns the second highest distinct salary?"),
        .option("A.", [.code(["SELECT MAX(salary)", "FROM emp;"])]), .option("B.", [.code(["SELECT salary FROM emp", "ORDER BY salary DESC", "LIMIT 1 OFFSET 1;"])]),
        .option("C.", [.code(["SELECT MAX(salary) FROM emp", "WHERE salary <", "  (SELECT MAX(salary) FROM emp);"])]), .option("D.", [.code(["SELECT MIN(salary) FROM emp", "GROUP BY salary;"])])]),
    flow("sql-normal-form-2", [.text("R(A, B, C, D) has the functional dependencies AB → C and C → D."), .text("What is the highest normal form R is in?")]
        + opts(["1NF", "2NF", "3NF", "BCNF"], upper)),
    flow("sql-small-text-2", [.text("Table orders:"), orders, .text("What does this query return?"),
        .code(["SELECT SUM(amount) FROM orders WHERE customer <> 'Ana';"])] + opts(["80", "150", "230", "60"], none), zoom: 0.65),
    flow("sql-er-3", [.text("Student and Course have a many-to-many relationship called Enrolls."),
        .text("What is the fewest tables needed to store this in a normalized relational schema?")] + opts(["1", "2", "3", "4"], upper)),
    flow("sql-all-having-125", [.text("Which statements about WHERE and HAVING are true? Select all that apply.")]
        + opts(["WHERE filters rows before they are grouped", "HAVING can use aggregate functions", "WHERE can use COUNT(*) directly",
                "HAVING runs before GROUP BY", "Both can appear in the same query"], lower)),
    flow("sql-all-filters-134", [.text("Table emp:"), emp, .text("Which conditions return exactly Cy and Eli? Select all that apply.")]
        + opts(["WHERE salary > 5000", "WHERE salary >= 5000", "WHERE salary BETWEEN 5500 AND 7000", "WHERE NOT salary <= 5000", "WHERE salary IN (6000, 7500)"], upper)),
    flow("sql-all-acid-1246", [.text("Which of these are ACID properties? Select all that apply.")]
        + opts(["Atomicity", "Consistency", "Availability", "Isolation", "Partition tolerance", "Durability"], none)),
    flow("nosql-mongo-find-3", [.text("The users collection contains:"),
        .code(["{ name: \"Ana\", age: 30, tags: [\"db\", \"ml\"] }", "{ name: \"Ben\", age: 22, tags: [\"db\"] }", "{ name: \"Cy\",  age: 41, tags: [\"web\"] }", "{ name: \"Dee\", age: 26, tags: [\"db\"] }"]),
        .text("Who does this return?"), .code(["db.users.find({ age: { $gt: 25 }, tags: \"db\" })"])] + opts(["Dee", "Ana, Ben and Dee", "Ana and Dee", "Nobody"], upper)),
    flow("nosql-mongo-aggregate-2", [.text("The sales collection contains:"),
        .table(["item", "qty"], [["pen", "5"], ["ink", "2"], ["pen", "10"], ["ink", "7"], ["cap", "1"]]),
        .code(["db.sales.aggregate([", "  { $match: { qty: { $gte: 2 } } },", "  { $group: { _id: \"$item\", total: { $sum: \"$qty\" } } }", "])"]), .text("What is the result?")]
        + opts(["pen 15, ink 9, cap 1", "pen 15, ink 9", "pen 10, ink 7", "pen 15, ink 7"], upper)),
    flow("nosql-mongo-update-3", [.text("A document is { _id: 1, n: 3, tags: [\"x\"] }. What is it after this update?"),
        .code(["db.c.updateOne({ _id: 1 },", "  { $inc: { n: 2 }, $addToSet: { tags: \"x\" } })"])]
        + opts(["n: 2, tags: [\"x\"]", "n: 5, tags: [\"x\", \"x\"]", "n: 5, tags: [\"x\"]", "n: 3, tags: [\"x\", \"x\"]"], upper)),
    flow("nosql-cap-2", [.text("During a network partition, a database rejects writes so that all replicas stay identical."), .text("Which kind of system is it?")]
        + opts(["AP", "CP", "CA", "BASE"], upper)),
    flow("nosql-redis-4", [.text("What does the last command return?"), .code(["ZADD s 10 a 5 b 7 c", "ZREVRANGE s 0 1"])]
        + opts(["b, c", "a, b", "a", "a, c"], upper)),
    flow("nosql-all-cassandra-13", [.text("A Cassandra table has PRIMARY KEY ((user_id), ts) and a regular column name, with no indexes."),
        .text("Which conditions work without ALLOW FILTERING? Select all that apply.")]
        + opts(["WHERE user_id = 5", "WHERE ts > '2026-01-01'", "WHERE user_id = 5 AND ts > '2026-01-01'", "WHERE name = 'Ana'"], lower)),
    flow("nosql-all-document-13", [.text("Which of these are document databases? Select all that apply.")]
        + opts(["MongoDB", "Redis", "CouchDB", "Neo4j", "Cassandra"], none)),
]
