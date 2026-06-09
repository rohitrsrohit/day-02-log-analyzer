# Architecture — Log Analyzer & Report Generator

## Flow

```
CLI argument / config default
        │
        ▼
collect_log_files()
  ├── single file → use directly
  └── directory   → find *.log *.txt recursively
        │
        ▼
  for each file:
    analyze_file()
      ├── count_pattern()     grep -ci
      ├── keyword_frequency() grep -ci per keyword
      ├── extract_ips()       grep -oE + sort + uniq -c
      ├── http_status_summary() awk $9 filter
      ├── busiest_hour()      grep timestamps → cut → sort
      └── extract_errors()    grep error|critical|fatal
        │
        ▼
  generate_text_report()  → reports/report_TS.txt
  generate_html_report()  → reports/report_TS.html
        │
        ▼
  rotate old reports (keep last N)
```

## Key Tool Choices

| Task | Tool | Why |
|---|---|---|
| Pattern counting | `grep -ci` | Case-insensitive, returns 0 on no match |
| IP extraction | `grep -oE` regex | Portable, no Python needed |
| HTTP codes | `awk '{print $9}'` | Field 9 in Combined Log Format |
| Timestamp hours | `grep -oE` + `cut` | Works on any HH:MM:SS pattern |
| Top N lines | `sort \| uniq -c \| sort -rn` | Classic frequency counting idiom |
