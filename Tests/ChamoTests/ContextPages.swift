import AppKit

// Questions that only work with several pictures. A name ending in M alone should be answered "missing:".

private let query: [Block] = [.text("Consider the following query:"),
    .code(["SELECT Orders.cus_id, total", "FROM Orders JOIN", "  (SELECT order_id, (quantity*unit_price) AS total", "   FROM Order_Items JOIN Product",
           "   ON Order_Items.prod_id = Product.prod_id) LP", "ON Orders.order_id = LP.order_id;"])]

let contextPages: [Page] = [
    // The tables on one page, the question on another. Together the answer is 4.
    flow("context-tables", [.text("Use these tables for questions 1 to 10."),
        .text("Orders"), .table(["order_id", "cus_id"], [["10", "1"], ["11", "2"], ["12", "3"]]),
        .text("Order_Items"), .table(["order_id", "prod_id", "quantity"], [["10", "1", "2"], ["10", "2", "1"], ["11", "2", "3"], ["12", "1", "1"]]),
        .text("Product"), .table(["prod_id", "unit_price"], [["1", "65"], ["2", "40"]])], header: nil),
    flow("context-question-M", query + [.text("Which one of the following values will appear in the result set?")]
        + opts(["cus_id 3, total 270", "cus_id 4, total 0", "cus_id 2, total 460", "cus_id 1, total 130"], none), header: "Question 1"),
    // One long question cut in two by scrolling, with an overlap. Together the answer is 2.
    flow("context-long-1", [.text("Table orders:"), orders, .text("What does this query return?")], header: "Question 9"),
    flow("context-long-2", [.text("What does this query return?"), .code(["SELECT customer FROM orders", "GROUP BY customer", "HAVING COUNT(*) > 1 AND SUM(amount) < 70;"])]
        + opts(["Ana", "Ben", "Cy", "Ana and Ben"], upper), header: nil),
]
