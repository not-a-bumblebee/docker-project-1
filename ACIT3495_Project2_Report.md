# ACIT 3495 Project 2 Technical Report
### Group 13: Nicholas Hoong and Thuc Nguyen

 
Continuing with the analytics option from Project 1, we deployed it to the cloud on Google Kubernetes Engine and used Horizontal Pod Autoscaling the analytics service. It scaled from 1 to 5 replicas under load, and the added pods shared the work.
 
## 1. Architecture
 
The application runs on GKE Autopilot (cluster `cluster-1`, region `northamerica-northeast1`, namespace `acit3495`). Users reach the web app through a LoadBalancer at `http://35.203.43.110`.
 
```mermaid
flowchart LR
    user([User / browser]) -->|"http://35.203.43.110"| web
    hub[(Docker Hub images)] -.->|pull| ns
    subgraph gcp["Google Cloud: GKE Autopilot, cluster-1"]
        subgraph ns["Namespace: acit3495"]
            web["web-app<br/>LoadBalancer"]
            auth["auth-service<br/>ClusterIP 3000"]
            analytics["analytics-service<br/>ClusterIP 6000, 1-5 pods"]
            hpa["analytics-hpa<br/>CPU target 60%"]
            mysql[("MySQL<br/>StatefulSet, 10Gi")]
            mongo[("MongoDB<br/>StatefulSet, 10Gi")]
            web --> auth
            web --> analytics
            web --> mysql
            web --> mongo
            auth --> mysql
            analytics --> mysql
            analytics --> mongo
            hpa -.->|scales| analytics
        end
    end
```
 
| Component | Workload | Service | CPU / memory requests | CPU / memory limits | Health probe |
| --- | --- | --- | --- | --- | --- |
| web-app | Deployment | LoadBalancer, 80 → 5000 | 250m / 512Mi | 1 / 1Gi | HTTP `/login` |
| auth-service | Deployment | ClusterIP, 3000 | 250m / 512Mi | 500m / 1Gi | TCP 3000 |
| analytics-service | Deployment | ClusterIP, 6000 | 250m / 512Mi | 1 / 1Gi | TCP 6000 |
| MySQL | StatefulSet | Headless, 3306 | 500m / 1Gi | 1 / 2Gi | `mysqladmin ping` |
| MongoDB | StatefulSet | Headless, 27017 | 500m / 1Gi | 1 / 2Gi | `mongosh` ping |
 
- All workloads have readiness and liveness probes. The databases also have startup probes.
- MySQL and MongoDB each have a 10Gi persistent volume claim (`standard-rwo`).
- Settings are stored in ConfigMaps and sensitive values in the Secret `app-secrets`.
- The web app calls the auth and analytics services, saves grades to MySQL and reads results from MongoDB. The auth service checks accounts in MySQL. The analytics service reads grades from MySQL and writes statistics to MongoDB.
- The application images come from our Project 1 GitHub Actions pipeline, which tests, builds, scans and publishes them to Docker Hub.
 
## 2. HPA configuration
 
`analytics-hpa` scaled the analytics service, which does the processing and holds no data of its own.
 
| Setting | Value |
| --- | --- |
| Replicas | minimum 1, maximum 5 |
| Metric | average CPU utilization, target 60% of the 250m request |
| Scale up | 10 s stabilization window, up to 2 pods per 10 s |
| Scale down | 20 s stabilization window, 1 pod per 15 s |
 
## 3. Load-testing scenarios
 
We ran k6 from the Google Cloud terminal against `POST /trigger-analytics`.
 
| Scenario | Script | Stages (duration → virtual users) |
| --- | --- | --- |
| Low demand | `low_test.js` | 30s → 10, 1m → 7, 1m → 11, 1m → 14 |
| Increasing demand | `incr_test.js` | 0s → 10, 1m → 20, 1m → 40, 1m → 60 |
| Decreasing demand | `decr_test.js` | 1m → 60, 1m → 30, 1m → 10, 1m → 0 |
 
Requests went through `kubectl proxy --port=8001` to the analytics Service, so they were spread across ready pods. Response times include this extra hop. A shell script logged the HPA, pods and CPU usage during each test, and k6 saved a JSON summary.

We also tried another scenario for the demo; trying to show both the increasing and decreasing load cases in one test with (`scale_out_in_test.js`), but it ended up being similar to the decreasing test.
 
## 4. Results
 
| Measure | Low | Increasing | Decreasing |
| --- | --- | --- | --- |
| Maximum virtual users | 14 | 60 | 60 |
| Replicas | 1 → 2 | 1 → 5 | 1 → 5 → 3 |
| Peak HPA CPU utilization | 73% | 93% | 246% |
| Peak CPU, busiest pod | 193m | 252m | 617m |
| Total requests | 1,660 | 4,515 | 4,704 |
| Throughput (req/s) | 7.88 | 24.86 | 19.57 |
| Average response (ms) | 159 | 254 | 301 |
| p95 response (ms) | 258 | 619 | 922 |
| Failed requests | 0 | 4 (0.09%) | 8 (0.17%) |
 
**Scaling over time**
 
| Test | Time | HPA CPU utilization | Replicas |
| --- | --- | --- | --- |
| Increasing | 08:05:50 | 0% | 1 |
| Increasing | 08:06:41 | 93% | 2 |
| Increasing | 08:07:23 | 91% | 4 |
| Increasing | 08:08:13 | 71% | 5 |
| Decreasing | 08:32:52 | 0% | 1 |
| Decreasing | 08:33:56 | 125% | 3 |
| Decreasing | 08:34:17 | 179% | 5 |
| Decreasing | 08:35:51 | 27% | 4 |
| Decreasing | 08:36:26 | 18% | 3 |
 
 
## 5. Analysis
 
### Did the backend scale out and in?
From our data we can confirm that the backend scaled out and in, as observed in our decreasing scenario, the analytic replicas went from 1 to 5 to 3 as the load fell. 
 
### Did horizontal scaling help handle more requests?
 Yes, the new pods took real traffic: at the end of the increasing test, all five were using 123 to 236m each. 
 
### How did performance change under increasing load?
As for what changed under increasing load, when we went from the low to increasing test, throughput went from about 8 to 25 requests per second, peak CPU utilization went from 73 to 93 percent, and average response time went from 159 to 254 milliseconds

### What limitations and bottlenecks did we observe?
 
- Scaling is not instant where the increasing test took 143 s to reach 5 replicas.
- Only analytics scales, so the databases could become bottlenecks with enough traffic. Neither reached its 1-core limit: MongoDB peaked at 405m and MySQL at 260m.
- The analytics service opens new database connections on every request and never closes the MongoDB client. We did not measure the effect.
- 12 requests failed across the two heavier tests. The cause was not recorded; later reruns showed refused connections to the cluster API server, which the test traffic passed through.
