# The address lists

`assets/data/ph_addresses.json` holds the Province, City and Barangay choices of the enrollment
forms, and the ZIP code of each city or town that has a single one. It is made by
`tool/build_addresses.py`. Do not edit it by hand: change the script and run it again.

| What | Where it comes from | License |
|---|---|---|
| Provinces, cities, barangays | Philippine Standard Geographic Code, 2nd quarter 2025, Philippine Statistics Authority, as packaged in [@jobuntux/psgc](https://github.com/jobuntux/psgc) 0.2.1 | MIT, see `PSGC_LICENSE.txt` |
| ZIP codes | [GeoNames](https://www.geonames.org) postal codes, file `PH.txt` | CC BY 4.0 |

Checked on 29 December 2026: of the 965 places also found in a second list taken from PHLPost,
964 have the same ZIP code. The other one is a mistake in that second list.

What the script changes:

- Highly urbanized cities are listed beside the provinces. They are put back inside one: Cebu City is under Cebu.
- "City of Mandaue" is written "Mandaue City".
- The cities of the National Capital Region are under "Metro Manila". The districts of Manila are one city, "Manila".
- Metro Manila has a ZIP code per barangay, so none is filled in there.

A place that is missing here can still be typed on the form.
