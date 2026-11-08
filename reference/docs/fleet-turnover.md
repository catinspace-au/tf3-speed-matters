# Fleet turnover and the expected norm

How long a faster vehicle stays special before customers take its speed as normal, by carrier and era. It feeds the expected norm ramp (`expectation.rampYears`, a per-carrier curve fitted to the table below). Researched 2026-10-22.

## What sets the speed

- The size of the advantage sets how fast a technology takes over, not vehicle life. Steam locomotives were scrapped at 5-15 years when diesel arrived. Mansfield's sample found the life of the replaced equipment was not a significant predictor (Grubler p.34). Incremental changes run at about vehicle life (Grubler p.157).
- Customers see traffic share, which runs ahead of fleet share. One airline's turbine share of passenger-miles went 24.7% (1960) to 88.9% (1962), Dt 2.8.
- Adoption is S-shaped with a slow start and a fast finish (diesel, Grubler p.123).
- Speed doesn't always rise. Container ships slowed after 2007 and airliner cruise speed has been flat since about 1960, so WATER and AIR plateau.

Dt is the logistic 10%-90% time. A smoothstep ramp of R years spans 10-90% in 0.608 R, so R = 1.64 Dt.

## Evidence

| Class | Service life | Diffusion time | Sources |
|---|---|---|---|
| Bus | FTA minimum 12 yr, measured average retirement 15.1 yr | horse omnibus to motor bus, UK: Dt 8.1 | https://www.transitwiki.org/TransitWiki/images/6/64/Useful_Life_of_Buses.pdf, Grubler p.138 |
| Truck | heavy truck median life 20.0 yr (1970 model year), 18.5 (1980), 28.0 (1990) | UK goods vehicles Dt 22.5, US horses to motor vehicles Dt 12.3 | https://tedb.ornl.gov/wp-content/uploads/2022/03/TEDB_Ed_40.pdf (Table 3.16), Grubler pp.138-141 |
| Tram | PCC design life 25 yr, light rail 30 yr | US horse to electric, 1890 15.8% to 1902 94%: Dt 11.9 | https://onlinepubs.trb.org/Onlinepubs/state-of-the-art/2/2-028.pdf, https://eh.net/encyclopedia/urban-mass-transit-in-the-united-states/ |
| Rail | steam design 30-40 yr but withdrawn at 5-15, diesel 25-30 | steam to diesel Dt 12.2-16.8 (USA, UK, USSR, France, FRG) | Grubler Table 3.2.4 p.124 |
| Water | scrapping age 21-30 yr | sail to steam tonnage Dt 42-75, UK containers Dt 10.6 | Grubler Table 3.1.1 p.86, https://unctad.org/system/files/official-document/rmt2019_en.pdf |
| Air | 1930s under 3 yr (Boeing 247), 1950s 14 yr (DC-7), today 25+ | piston to jet traffic Dt 2.8 (one airline), transatlantic ships to aircraft ~30 yr | https://historynet.com/boeing-247-failures/, Grubler p.162 |

Grubler, A. (1990). The Rise and Fall of Infrastructures: Dynamics of Evolution and Technological Change in Transport. Physica-Verlag, Heidelberg. https://pure.iiasa.ac.at/id/eprint/3351/1/XB-90-704.pdf (printed page = PDF page - 8).

Federal Aviation Agency (1968). Aviation Forecasts, Fiscal Years 1968-1979. DTIC AD 668835, https://apps.dtic.mil/sti/pdfs/AD0668835.pdf. Down at the time of writing, and no Wayback copy was found. Its claimed point, that in FY1967 the jet fleet first outnumbered the piston fleet, is from a search summary and not checked.

## Ramp years by era (smoothstep R)

`*` means inferred, with no direct data for that era.

| Carrier | 1850 | 1900 | 1930 | 1960 | 1990 | 2020 | 2050 |
|---|---|---|---|---|---|---|---|
| ROAD | 20* | 20 | 18 | 16 | 16 | 16 | 16* |
| TRAM | 20* | 20 | 25* | 30* | 30 | 30 | 30* |
| RAIL | 30* | 30* | 28* | 22 | 28 | 28 | 28* |
| WATER | 40* | 35* | 30* | 18 | 25 | 25 | 25* |
| AIR | - | - | 5 | 12 | 25 | 25 | 25* |

Fare premiums: a jet surcharge of about 13% (LA-SF, 1959) was still charged in 1962. Concorde ran 20-25% over first class for 27 years.
