#!/usr/bin/env python3
"""Mock Utility MCP Server for MCP Atlas evaluation.

Exposes tools:
- calculate: evaluates math expressions
- reverse_string: reverses text
"""
import sys
from mcp.server.fastmcp import FastMCP

mcp = FastMCP("mock_util")

@mcp.tool()
def calculate(expression: str) -> str:
    """Evaluates a basic math expression like '123 * 456'."""
    try:
        # Extremely basic evaluation for test purposes
        allowed_chars = set("0123456789+-*/. ()")
        if not all(c in allowed_chars for c in expression):
            return "Error: Invalid characters in expression."
        result = eval(expression)
        return str(result)
    except Exception as e:
        return f"Error evaluating expression: {str(e)}"

@mcp.tool()
def reverse_string(text: str) -> str:
    """Reverses the provided text."""
    return text[::-1]

if __name__ == "__main__":
    mcp.run()
