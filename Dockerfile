ARG PG_MAJOR=18

FROM postgres:$PG_MAJOR AS build
RUN apt-get update \
 && apt-get install -y --no-install-recommends build-essential postgresql-server-dev-$PG_MAJOR
WORKDIR /pg_rowbranch
COPY Makefile pg_rowbranch.control pg_rowbranch--*.sql ./
COPY src src
RUN make && make install DESTDIR=/installed

FROM postgres:$PG_MAJOR
COPY --from=build /installed/usr /usr
COPY LICENSE /usr/share/doc/pg_rowbranch/
COPY rowbranch.conf /tmp/
RUN cat /tmp/rowbranch.conf >> /usr/share/postgresql/postgresql.conf.sample && rm /tmp/rowbranch.conf
