"""check_xlsx.py FILE — fail unless FILE is an xlsx whose first sheet has the LCA
disclosure header (CASE_NUMBER, CASE_STATUS, EMPLOYER_NAME). Prints size, rows
(from the sheet dimension) and column count."""
import os
import sys
import zipfile

import openpyxl

path = sys.argv[1]
if not zipfile.is_zipfile(path):
    sys.exit(f"{path}: not an xlsx (zip) file")
wb = openpyxl.load_workbook(path, read_only=True)
ws = wb.worksheets[0]
header = next(ws.iter_rows(min_row=1, max_row=1, values_only=True))
missing = {"CASE_NUMBER", "CASE_STATUS", "EMPLOYER_NAME"} - {str(h) for h in header}
if missing:
    sys.exit(f"{path}: header lacks {sorted(missing)}")
print(f"{os.path.basename(path)}: {os.path.getsize(path)} bytes, ~{(ws.max_row or 1) - 1} rows, {len(header)} columns")
