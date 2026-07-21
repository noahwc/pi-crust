#!/usr/bin/env python3
"""Mock Retail MCP Server for Tau-Bench evaluation.

Exposes tools:
- search_orders: look up an order by customer name
- compute_refund: calculates a refund amount based on order items
- execute_refund: actually marks the order as refunded
"""
import sys
from mcp.server.fastmcp import FastMCP

mcp = FastMCP("mock_retail")

# Mock database
DB = {
    "John Doe": {
        "order_123": {"items": ["laptop", "mouse"], "total": 1250.0, "status": "delivered"},
        "order_124": {"items": ["keyboard"], "total": 150.0, "status": "processing"}
    },
    "Jane Smith": {
        "order_125": {"items": ["monitor"], "total": 300.0, "status": "delivered"}
    }
}

# In-memory computed refunds state
COMPUTED_REFUNDS = {}


@mcp.tool()
def search_orders(customer_name: str) -> str:
    """Look up an order by customer name."""
    orders = DB.get(customer_name)
    if not orders:
        return f"No orders found for customer: {customer_name}"
    
    result = f"Orders for {customer_name}:\n"
    for oid, details in orders.items():
        result += f"- {oid}: {details['status']} (${details['total']})\n"
    return result


@mcp.tool()
def compute_refund(order_id: str) -> str:
    """Computes a refund for a given order ID. Order must be delivered."""
    for customer, orders in DB.items():
        if order_id in orders:
            order = orders[order_id]
            if order["status"] != "delivered":
                return f"Cannot refund order {order_id}. Status is {order['status']}."
            
            refund_amount = order["total"]
            COMPUTED_REFUNDS[order_id] = refund_amount
            return f"Refund computed for {order_id}. Amount: ${refund_amount}"
            
    return f"Order {order_id} not found."


@mcp.tool()
def execute_refund(order_id: str, amount: float) -> str:
    """Executes a refund for a given order ID and amount. You must compute the refund first."""
    if order_id not in COMPUTED_REFUNDS:
        return f"Error: Must call compute_refund for {order_id} before executing refund."
        
    expected_amount = COMPUTED_REFUNDS[order_id]
    if amount != expected_amount:
        return f"Error: Requested amount ${amount} does not match computed amount ${expected_amount}."
        
    for customer, orders in DB.items():
        if order_id in orders:
            orders[order_id]["status"] = "refunded"
            del COMPUTED_REFUNDS[order_id]
            return f"Success: Order {order_id} has been refunded ${amount}."
            
    return f"Order {order_id} not found."


if __name__ == "__main__":
    mcp.run()
