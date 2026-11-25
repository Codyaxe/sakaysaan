# Philippine Public Transport Fare Estimates

**Reference date:** September 28, 2026  
**Currency:** Philippine Peso (PHP)  
**Coverage:** Philippines, with Batangas-oriented estimates where route-specific fares are unavailable.

> **Disclaimer:** Official rates and approximate modeling assumptions are distinguished. Estimated fares are not guaranteed operator tariffs.

## 1. Normalized Fare Table

| Vehicle Type                | Base Fare (PHP) | Base Distance |         Additional Fare |
| --------------------------- | --------------: | ------------: | ----------------------: |
| Modern Jeepney              |           17.00 |          4 km |                 2.40/km |
| Traditional Jeepney         |           14.00 |          4 km |                 2.00/km |
| Ordinary City Bus           |           15.00 |          5 km |                 2.49/km |
| Aircon City Bus             |           18.00 |          5 km |                 2.98/km |
| Provincial Ordinary Bus     |           12.00 |          5 km |                 2.20/km |
| Provincial Aircon Bus       |           12.25 |          5 km |                 2.45/km |
| Provincial Deluxe Bus       |           13.00 |          5 km |                 2.60/km |
| Provincial Super Deluxe Bus |           13.50 |          5 km |                 2.70/km |
| Provincial Luxury Bus       |           16.75 |          5 km |                 3.35/km |
| Traditional UV Express      |     15.00–25.00 |          4 km |                 2.60/km |
| Modern UV Express           |     18.00–30.00 |          4 km |                 3.00/km |
| Regular Taxi                |           65.00 |     Flag-down |     13.50/km + 2.00/min |
| Silver Premium Taxi         |           80.00 |     Flag-down |     17.50/km + 2.50/min |
| Gold Premium Taxi           |           95.00 |     Flag-down |     20.50/km + 3.00/min |
| Airport Taxi                |          115.00 |   First 500 m | 4.00/300 m + 4.00/2 min |
| TNVS Hatchback              |           55.00 |          Base |     13.00/km + 2.00/min |
| TNVS Sedan                  |           65.00 |          Base |     15.00/km + 2.00/min |
| TNVS AUV/SUV                |           75.00 |          Base |     18.00/km + 2.00/min |
| TNVS Premium                |          165.00 |          Base |     36.00/km + 4.00/min |
| P2P Bus                     |    80.00–200.00 |    First 5 km |          10.00–20.00/km |
| Ferry                       |   100.00–300.00 |    First 5 km |          10.00–25.00/km |
| Tricycle                    |     20.00–40.00 |    First 2 km |           5.00–15.00/km |

**Important:** Provincial bus base fares above are published September 2026 rates. The UV Express, P2P, ferry and tricycle ranges are provisional modeling assumptions, not official universal fares.

## 2. Fare Calculation

For distance-based fares:

`fare = base_fare + max(0, distance_km - base_distance_km) * additional_fare_per_km`

For metered vehicles:

`fare = base_fare + (distance_km * per_km_rate) + (duration_minutes * per_minute_rate)`

For P2P buses and ferries, use published operator-specific fares whenever available.

For tricycles, prioritize the applicable municipal or city fare ordinance.

## 3. Fare Confidence Classification

| Classification     | Description                                                               |
| ------------------ | ------------------------------------------------------------------------- |
| official           | Published by LTFRB or another government authority                        |
| operator_published | Published by the transport operator                                       |
| estimated          | Approximate fare used when verified route-specific pricing is unavailable |

## 4. Passenger Discounts

| Passenger Category           | Discount |
| ---------------------------- | -------: |
| Student                      |      20% |
| Senior Citizen               |      20% |
| Person with Disability (PWD) |      20% |

Subject to applicable eligibility and transport regulations.

## 5. Sources

### Official and Government Sources

1. LTFRB – Official Website and Fare Matrices  
   https://ltfrb.gov.ph/

2. PTV News – LTFRB Releases New Matrices for PUV Fare Hikes Effective September 28, 2026  
   https://ptvnews.ph/ltfrb-releases-new-matrices-for-puv-fare-hikes-effective-sept-28/

3. Philippine Information Agency – LTFRB Reminds PUV Operators and Drivers to Display Updated Fare Matrix  
   https://pia.gov.ph/news/ltfrb-reminds-puv-operators-drivers-to-display-updated-fare-matrix/

4. Presidential Communications Office – September 28, 2026 Fare Adjustment Announcement  
   https://pco.gov.ph/news_releases/palace-govt-balances-transport-support-commuter-welfare-amid-fare-hike-and-rising-fuel-prices/

5. Batangas City Ordinance 2021-14 – Tricycle Fare Regulations  
   https://www.batangascity.gov.ph/web/images/Ordinances2021/ORD2021-14.pdf

6. Batangas City Government – Tricycle Fare Matrix Announcement (April 17, 2024)  
   https://batangascity.gov.ph/web/current-news/6358-fare-matrix-sa-mga-traysikel-ipatutupad-sa-batangas-city

### Secondary Sources

7. Philstar – Jeepney Fares Up to ₱14 Starting September 28; Buses, Taxis and TNVS Also Increase  
   https://www.philstar.com/headlines/2026/09/27/2559277/jeepney-fares-p14-starting-sept-28-buses-taxis-tnvs-also-hike-rates/

8. Philippine Information Agency – Batangas-Calapan Ferry Fare Adjustments  
   https://pia.gov.ph/news/2-shipping-lines-slash-batangas-calapan-ferry-fares-1-other-seen-to-roll-back-next/

## 6. Data Quality Notes

- Use official fare matrices when available.
- Use operator-published fares for fixed-route P2P and ferry services.
- Use municipal ordinances for tricycle pricing.
- Treat estimated ranges as fallback values only.
- Record the source URL, effective date and last verification date for every fare.
- Never represent an estimated fare as an official tariff.
