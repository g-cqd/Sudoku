---
name: site-guide
description: Read pages from Sudoku as Markdown or query its read-only MCP endpoint.
---

# Sudoku Agent Guide

## Markdown Content Negotiation

Request any page URL with `Accept: text/markdown` to receive the clean Markdown twin with an `x-markdown-tokens` header:

```http
GET https://g-cqd.github.io/Sudoku/ HTTP/2
Accept: text/markdown
```

## Page Index & Documentation

- Site summary index: `https://g-cqd.github.io/Sudoku/llms.txt`
- Full Markdown bundle: `https://g-cqd.github.io/Sudoku/llms-full.txt`
- Machine-readable page catalog: `https://g-cqd.github.io/Sudoku/api/pages.json`
- OpenAPI specification: `https://g-cqd.github.io/Sudoku/api/openapi.json`

## Read-Only MCP Endpoint

Send JSON-RPC 2.0 requests to `https://g-cqd.github.io/Sudoku/mcp` (`list_pages`, `search_pages`, `read_page`).
