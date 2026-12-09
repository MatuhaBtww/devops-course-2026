# DevOps VM monitoring

Run on the Ubuntu lab VM in the monitoring project directory.

```bash
sudo docker compose config --quiet
sudo docker compose up -d
sudo docker compose ps
sudo ss -tlnp
```

From the controller, open the SSH tunnel and keep it open during the test:

```bash
ssh -N -o ExitOnForwardFailure=yes -L 127.0.0.1:3000:127.0.0.1:3000 \
  -L 127.0.0.1:9090:127.0.0.1:9090 devops
```

Open Prometheus at http://127.0.0.1:9090/targets and Grafana at http://127.0.0.1:3000.
Change the initial Grafana password and import dashboard.json. All monitoring service
listeners use the VM loopback interface. The demo container has no network access.

Collect a baseline, run the bounded demo load from the handout, and compare the
dashboard and docker stats before, during, and after the load. Stop and start
only node-exporter for the target outage test. Preserve both named volumes
when performing the compose down/up persistence test.
