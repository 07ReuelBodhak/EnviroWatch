# EnviroWatch Hackathon Presentation — Verified References

All sources below were checked on **2026-12-06** and align with the implemented EnviroWatch architecture (`README.md`, `D-014`, `D-015`, FastAPI backend, and Flutter mobile app).

## 1. AI Vision & Inference

1. **Images and Vision Documentation (GroqDocs)**
   - **Publisher / Organization:** Groq, Inc.
   - **URL:** https://console.groq.com/docs/vision
   - **Accessed:** 2026-12-06
   - **Relevance:** Multimodal vision inference API used by EnviroWatch's single-call LangGraph screening workflow (`qwen/qwen3.8-27b`).

## 2. Mobile Capture & Camera Architecture

2. **image_picker Package Documentation**
   - **Publisher / Organization:** Flutter Team (`flutter.dev`) / pub.dev
   - **URL:** https://pub.dev/packages/image_picker
   - **Accessed:** 2026-12-06
   - **Relevance:** Enforces `ImageSource.camera`-only environmental capture and `retrieveLostData()` recovery on Android.

3. **camera Package Documentation**
   - **Publisher / Organization:** Flutter Team (`flutter.dev`) / pub.dev
   - **URL:** https://pub.dev/packages/camera
   - **Accessed:** 2026-12-06
   - **Relevance:** Official Flutter camera plugin architecture backed by `camera_android_camerax` on Android.

4. **CameraX Overview**
   - **Publisher / Organization:** Android Developers (Google)
   - **URL:** https://developer.android.com/media/camera/camerax
   - **Accessed:** 2026-12-06
   - **Relevance:** Modern Android camera lifecycle and capture reliability foundation.

## 3. Geospatial Database & Mapping

5. **PostGIS: Geo Queries & Spatial Extensions**
   - **Publisher / Organization:** Supabase
   - **URL:** https://supabase.com/docs/guides/database/extensions/postgis
   - **Accessed:** 2026-12-06
   - **Relevance:** PostgreSQL + PostGIS `geography(Point, 4326)` columns, `GiST` spatial indexes, and `ST_DWithin` proximity queries.

6. **Tile Usage Policy**
   - **Publisher / Organization:** OpenStreetMap Foundation (OSMF) Operations
   - **URL:** https://operations.osmfoundation.org/policies/tiles/
   - **Accessed:** 2026-12-06
   - **Relevance:** Governs `flutter_map` tile requests, `User-Agent` identification (`com.envirowatch.envirowatch`), caching, and visible attribution.

## 4. Indian Environmental Regulation

7. **Solid Waste Management Rules, 2016 & Centralized Online Portal for SWM**
   - **Publisher / Organization:** Ministry of Environment, Forest and Climate Change (MoEF&CC) / Central Pollution Control Board (CPCB), Government of India
   - **URLs:** https://swmp.cpcb.gov.in/ and https://cpcb.nic.in
   - **Accessed:** 2026-12-06
   - **Relevance:** National regulatory framework for source segregation (wet, dry, domestic hazardous waste) and municipal/ULB waste handling responsibilities.

## 5. Peer-Reviewed Research

8. **Interventions of citizen science for mitigation and management of plastic pollution: Understanding sustainable development goals, policies, and regulations**
   - **Authors:** Sinha, R. K., Kumar, R., Phartyal, S. S., & Sharma, P.
   - **Journal / Publisher:** *Science of The Total Environment*, Vol. 955, Article 176621 (Elsevier)
   - **Publication Year:** 2024
   - **DOI / URL:** https://doi.org/10.1016/j.scitotenv.2024.176621
   - **Accessed:** 2026-12-06

9. **Citizen Science Impact on Environmental Monitoring towards SDGs Indicators: The CASE of SIMILE Project**
   - **Journal / Publisher:** *Water* (MDPI), Vol. 14, Issue 13, 2079
   - **Publication Year:** 2022
   - **DOI / URL:** https://doi.org/10.3390/w14132079
   - **Accessed:** 2026-12-06
