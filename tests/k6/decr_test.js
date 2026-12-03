import http from 'k6/http';
import { check, sleep } from 'k6';

export const options = {
  noConnectionReuse:true,
  stages: [
    { duration: '1m', target: 60 },
    { duration: '1m', target: 30 },
    { duration: '1m', target: 10 },
    { duration: '1m', target: 0 },

  ],
};

export default function () {
  const response = http.post(
    'http://127.0.0.1:8001/api/v1/namespaces/acit3495/services/analytics-service:6000/proxy/trigger-analytics',
    null
  );

  check(response, {
    'status is 200': (r) => r.status === 200,
  });
  if (response.status !== 200) {
    console.log(`${new Date().toISOString()} status=${response.status} body=${response.body}`);
  }

  sleep(1);
}