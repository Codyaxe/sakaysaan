import json
import pandas as pd

df = pd.read_csv("ltfrb_pdfs/LTFRB_MC_2021-023_routes.csv")

TERMINAL_COORDS = {
    "PITX": [120.9912, 14.5101],
    "NLET": [120.9467, 14.7937],
    "SRIT": [121.0977, 14.2831],
    "VGC": [120.9852, 14.7118],
    "ARANETA CUBAO": [121.0531, 14.6208],
}

CORRIDOR_SPLITS = {
    4: [("via Ilocos Coast", ["Laoag City, Ilocos Norte, Philippines"]),
        ("via Cagayan Valley", ["Ballesteros, Cagayan, Philippines"])],
    5: [("via Kennon Road", ["Kennon Road, Tuba, Benguet, Philippines"]),
        ("via Marcos Highway", ["Marcos Highway, Tuba, Benguet, Philippines"])],
    10: [("via Ilocos Sur / TPLEX", ["Vigan City, Ilocos Sur, Philippines"]),
         ("via Nueva Vizcaya", ["Solano, Nueva Vizcaya, Philippines"])],
    13: [("via Laoag City", ["Laoag City, Ilocos Norte, Philippines"]),
         ("via Solsona", ["Solsona, Ilocos Norte, Philippines"])],
    25: [("via Pozorrubio / TPLEX", ["Pozorrubio, Pangasinan, Philippines"]),
         ("via San Carlos & Dagupan", ["Dagupan City, Pangasinan, Philippines", "San Carlos City, Pangasinan, Philippines"])],
    31: [("via Tuguegarao", ["Tuguegarao City, Cagayan, Philippines"]),
         ("via Claveria / Ilocos", ["Claveria, Cagayan, Philippines", "Laoag City, Ilocos Norte, Philippines"])],
    33: [("via Tuguegarao & Roxas", ["Roxas, Isabela, Philippines"]),
         ("via Claveria / Ilocos", ["Claveria, Cagayan, Philippines", "Laoag City, Ilocos Norte, Philippines"])],
    40: [("via Tuguegarao", ["Tuguegarao City, Cagayan, Philippines"]),
         ("via Mallig", ["Mallig, Isabela, Philippines"])],
    63: [("via Gapan", ["Gapan City, Nueva Ecija, Philippines"]),
         ("via San Isidro", ["San Isidro, Nueva Ecija, Philippines"])],
    73: [("via Quezon Road", ["San Simon, Pampanga, Philippines"]),
         ("via Baliwag", ["Baliwag, Bulacan, Philippines"])],
    74: [("via NLEX", ["San Fernando, Pampanga, Philippines"]),
         ("via MacArthur Highway", ["Apalit, Pampanga, Philippines", "Malolos, Bulacan, Philippines"])],
    84: [("via SCTEX", ["Dinalupihan, Bataan, Philippines", "Porac, Pampanga, Philippines"]),
         ("via San Fernando & MacArthur", ["San Fernando, Pampanga, Philippines", "Malolos, Bulacan, Philippines"])],
    86: [("via Tagaytay & Coastal", ["Nasugbu, Batangas, Philippines", "Tagaytay City, Cavite, Philippines"]),
         ("via Cuenca & Carmona", ["Cuenca, Batangas, Philippines", "Carmona, Cavite, Philippines"])],
    87: [("via STAR Tollway & SLEX", ["Sto. Tomas, Batangas, Philippines", "Calamba City, Laguna, Philippines"]),
         ("via Lipa & San Jose", ["San Jose, Batangas, Philippines", "Lipa City, Batangas, Philippines"])],
    89: [("via Tagaytay", ["Tagaytay City, Cavite, Philippines"]),
         ("via Cuenca & Lipa", ["Cuenca, Batangas, Philippines", "Lipa City, Batangas, Philippines"])],
    91: [("via Tagaytay", ["Tagaytay City, Cavite, Philippines"]),
         ("via Lemery, Cuenca & Lipa", ["Lemery, Batangas, Philippines", "Cuenca, Batangas, Philippines", "Lipa City, Batangas, Philippines"])],
    96: [("via Mendez & Tagaytay", ["Mendez, Cavite, Philippines", "Tagaytay City, Cavite, Philippines"]),
         ("via Trece Martires", ["Trece Martires City, Cavite, Philippines"])],
    97: [("via Alfonso & Tagaytay", ["Alfonso, Cavite, Philippines", "Tagaytay City, Cavite, Philippines"]),
         ("via Gen. Aguinaldo & Naic", ["General Emilio Aguinaldo, Cavite, Philippines", "Naic, Cavite, Philippines"])],
    99: [("via Tagaytay", ["Tagaytay City, Cavite, Philippines"]),
         ("via Dasmariñas", ["Indang, Cavite, Philippines", "Dasmariñas City, Cavite, Philippines"])],
    112: [("via Manila East Rd / Tanay", ["Tanay, Rizal, Philippines"]),
          ("via Pila, Bay & Calamba", ["Pila, Laguna, Philippines", "Bay, Laguna, Philippines", "Calamba City, Laguna, Philippines"])],
    113: [("via Los Baños & Calamba", ["Los Baños, Laguna, Philippines", "Calamba City, Laguna, Philippines"]),
          ("via Pila & Masapang", ["Pila, Laguna, Philippines", "Victoria, Laguna, Philippines"])],
    128: [("via Quirino / Andaya Hwy", ["Sipocot, Camarines Sur, Philippines", "Del Gallego, Camarines Sur, Philippines"]),
          ("via Naga & Daet", ["Naga City, Camarines Sur, Philippines", "Daet, Camarines Norte, Philippines"]),
          ("via Ligao & Buhi", ["Ligao City, Albay, Philippines", "Buhi, Camarines Sur, Philippines"])],
    131: [("via Quirino / Andaya Hwy", ["Sipocot, Camarines Sur, Philippines", "Del Gallego, Camarines Sur, Philippines"]),
          ("via Legazpi", ["Legazpi City, Albay, Philippines"]),
          ("via Ragay", ["Ragay, Camarines Sur, Philippines"]),
          ("via Naga, Daet & Gumaca", ["Naga City, Camarines Sur, Philippines", "Daet, Camarines Norte, Philippines", "Gumaca, Quezon, Philippines"])],
    153: [("via Tabaco RoRo", ["San Andres, Catanduanes, Philippines", "Tabaco City, Albay, Philippines"]),
          ("via Caramoan RoRo", ["Caramoan, Camarines Sur, Philippines", "Sipocot, Camarines Sur, Philippines"])],
    159: [("via Pilar Port RoRo", ["Pilar, Sorsogon, Philippines"]),
          ("via Bulan Port RoRo", ["Bulan, Sorsogon, Philippines"])],
    167: [("via Quirino / Andaya Hwy", ["Polangui, Albay, Philippines", "Naga City, Camarines Sur, Philippines", "Sipocot, Camarines Sur, Philippines"]),
          ("via Daet & Sta. Elena", ["Daet, Camarines Norte, Philippines", "Santa Elena, Camarines Norte, Philippines"])],
    176: [("via Allen RoRo", ["Allen, Northern Samar, Philippines", "Matnog, Sorsogon, Philippines"]),
          ("via Naga & Daet", ["Allen, Northern Samar, Philippines", "Naga City, Camarines Sur, Philippines", "Daet, Camarines Norte, Philippines"])],
    180: [("via Tacloban & Allen", ["Tacloban City, Leyte, Philippines", "Allen, Northern Samar, Philippines"]),
          ("via Abuyog & Baybay", ["Baybay City, Leyte, Philippines", "Abuyog, Leyte, Philippines"])],
    188: [("via Ormoc & Allen", ["Ormoc City, Leyte, Philippines", "Allen, Northern Samar, Philippines"]),
          ("via Sogod & Catbalogan", ["Sogod, Southern Leyte, Philippines", "Catbalogan City, Samar, Philippines"])],
}

SINGLE_DETOURS = {
    2: ("via Peñarrubia", ["Peñarrubia, Abra, Philippines"]),
    54: ("via Pantabangan", ["Pantabangan, Nueva Ecija, Philippines"]),
    55: ("via Gabaldon", ["Gabaldon, Nueva Ecija, Philippines"]),
    175: ("via Eastern Biliran", ["Biliran, Biliran, Philippines", "Culaba, Biliran, Philippines", "Caibiran, Biliran, Philippines"]),
    195: ("via Isulan & Tacurong", ["Senator Ninoy Aquino, Sultan Kudarat, Philippines", "Isulan, Sultan Kudarat, Philippines", "Tacurong City, Sultan Kudarat, Philippines"]),
}

expanded_rows = []
for _, row in df.iterrows():
    no = int(row["No"])
    term_lon, term_lat = TERMINAL_COORDS[row["Terminal"]]

    if no == 15:  # Split Vintar/Bacarra dual origin
        for town in ["Vintar", "Bacarra"]:
            expanded_rows.append({
                **row.to_dict(),
                "Origin": town,
                "Geocode_Query": f"{town}, Ilocos Norte, Philippines",
                "Corridor_Variant": "Standard",
                "Via_Waypoints": "[]",
                "Terminal_Lon": term_lon,
                "Terminal_Lat": term_lat,
            })
    elif no in CORRIDOR_SPLITS:
        for variant, via_list in CORRIDOR_SPLITS[no]:
            expanded_rows.append({
                **row.to_dict(),
                "Corridor_Variant": variant,
                "Via_Waypoints": json.dumps(via_list, ensure_ascii=False),
                "Terminal_Lon": term_lon,
                "Terminal_Lat": term_lat,
            })
    else:
        variant, via_list = SINGLE_DETOURS.get(no, ("Standard", []))
        expanded_rows.append({
            **row.to_dict(),
            "Corridor_Variant": variant,
            "Via_Waypoints": json.dumps(via_list, ensure_ascii=False),
            "Terminal_Lon": term_lon,
            "Terminal_Lat": term_lat,
        })

out_df = pd.DataFrame(expanded_rows)
out_df.to_csv("ltfrb_pdfs/LTFRB_MC_2021-0231_routes_expanded.csv", index=False)
print(f"Expanded {len(df)} base routes -> {len(out_df)} distinct corridors.")