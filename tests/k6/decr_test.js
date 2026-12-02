import http from 'k6/http';
import { check, sleep } from 'k6';

export const options = {
  stages: [
    { duration: '1m', target: 60 },
    { duration: '1m', target: 30 },
    { duration: '1m', target: 10 },
    { duration: '1m', target: 0 },

  ],
};

export default function () {
  const response = http.post(
    'http://127.0.0.1:6000/trigger-analytics',
    null
  );

  check(response, {
    'status is 200': (r) => r.status === 200,
  });

  sleep(1);
}