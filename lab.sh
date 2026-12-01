#!/usr/bin/env bash
#lab.sh -start, stop or check the practice lab
case "$1" in

        up)
        docker start juice > /dev/null && echo "Juice Shop starting: http://172.30.0.2:3000"
        ;;
        down)
        docker stop juice > /dev/null && echo "Juice Shop Stopped"
        ;;
        status)
        docker ps --filter name=juice --format '{{.Names}}:{{.Status}}'
        echo "labnet internal: $(docker network inspect -f '{{.Internal}}' labnet)"
        ;;
        *)
        echo "Usage: $0 up|down|status"
        exit 1
        ;;
esac
