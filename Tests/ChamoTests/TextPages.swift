import AppKit

// Fill-in-the-blank and short-answer pages, some of them about a drawing. Names end in T for a written answer.

func edge(_ c: CGContext, _ h: CGFloat, _ a: CGPoint, _ b: CGPoint) {
    c.move(to: CGPoint(x: a.x, y: h - a.y)); c.addLine(to: CGPoint(x: b.x, y: h - b.y)); c.strokePath()
}

let textPages: [Page] = [
    Page(name: "blank-having-T", items: chrome + question("The SQL clause that filters groups after GROUP BY is ________.", [])),
    Page(name: "blank-two-T", items: chrome + [T(s: "4", x: 640, y: 400, e: .any, size: 26), T(s: "2 points", x: 720, y: 400, e: .keep, size: 26), T(s: "Fill in the Blank", x: 900, y: 400, e: .any, size: 26),
        T(s: "A ________ key uniquely identifies each row of its own table, and a", x: 700, y: 500, e: .keep),
        T(s: "________ key refers to a row in another table.", x: 700, y: 560, e: .keep)]),
    // A binary search tree with a blank under it.
    Page(name: "blank-tree-T", items: chrome + [T(s: "Question 5", x: 700, y: 240, e: .keep, size: 30),
        T(s: "Consider this binary search tree:", x: 700, y: 330, e: .keep),
        T(s: "8", x: 1190, y: 440, e: .keep), T(s: "3", x: 990, y: 600, e: .keep), T(s: "10", x: 1380, y: 600, e: .keep),
        T(s: "1", x: 890, y: 760, e: .keep), T(s: "6", x: 1090, y: 760, e: .keep), T(s: "14", x: 1480, y: 760, e: .keep),
        T(s: "Its nodes in postorder are ________.", x: 700, y: 920, e: .keep)],
        draw: { c, h in
            let p = [CGPoint(x: 1200, y: 460), CGPoint(x: 1000, y: 620), CGPoint(x: 1400, y: 620), CGPoint(x: 900, y: 780), CGPoint(x: 1100, y: 780), CGPoint(x: 1500, y: 780)]
            for q in p { c.strokeEllipse(in: CGRect(x: q.x - 40, y: h - q.y - 40, width: 80, height: 80)) }
            for (a, b) in [(0, 1), (0, 2), (1, 3), (1, 4), (2, 5)] { edge(c, h, CGPoint(x: p[a].x, y: p[a].y + 40), CGPoint(x: p[b].x, y: p[b].y - 40)) }
        }),
    // An ER diagram; the drawing sits to the left of the question.
    Page(name: "short-er-T", items: chrome + [T(s: "Question 6", x: 600, y: 260, e: .keep, size: 30),
        T(s: "Customer", x: 660, y: 480, e: .keep), T(s: "Orders", x: 1200, y: 480, e: .keep), T(s: "1", x: 900, y: 440, e: .any, size: 28), T(s: "N", x: 1120, y: 440, e: .any, size: 28),
        T(s: "places", x: 960, y: 440, e: .keep, size: 28),
        T(s: "Which table should hold the foreign key, and why?", x: 1500, y: 480, e: .keep)],
        draw: { c, h in
            c.stroke(CGRect(x: 620, y: h - 550, width: 240, height: 100)); c.stroke(CGRect(x: 1160, y: h - 550, width: 220, height: 100))
            edge(c, h, CGPoint(x: 860, y: 500), CGPoint(x: 1160, y: 500))
        }),
    flow("short-query-T", [.text("Table emp:"), emp, .text("Write a query that returns the name of every employee earning more than 5000.")]),
    // No header and no question mark: nothing to go by, so the whole window is sent.
    Page(name: "short-explain-T", items: chrome + [T(s: "Explain the difference between WHERE and HAVING.", x: 700, y: 500, e: .any)], found: false),
]
