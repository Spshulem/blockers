const DAY = 86_400_000;
const HOUR = 3_600_000;

function workIntervals(from, through, zone) {
  const local = new Intl.DateTimeFormat('en-GB', {
    timeZone: zone, year: 'numeric', month: '2-digit', day: '2-digit',
    hour: '2-digit', minute: '2-digit', second: '2-digit', hourCycle: 'h23',
  });
  function localAsUTC(epoch) {
    const parts = Object.fromEntries(local.formatToParts(epoch).map(({ type, value }) => [type, value]));
    return Date.UTC(+parts.year, +parts.month - 1, +parts.day, +parts.hour, +parts.minute, +parts.second);
  }
  function workBoundary(wallTime) {
    // Re-evaluate the offset at the resulting instant so DST changes are accounted for.
    const estimate = wallTime + (wallTime - localAsUTC(wallTime));
    return estimate + (wallTime - localAsUTC(estimate));
  }

  const intervals = [];
  for (let day = Math.floor(from / DAY) * DAY - DAY; day <= through + DAY; day += DAY) {
    if ([0, 6].includes(new Date(day).getUTCDay())) continue;
    const start = Math.max(from, workBoundary(day + 9 * HOUR));
    const end = Math.min(through, workBoundary(day + 17 * HOUR));
    if (start < end) intervals.push([start, end]);
  }
  return intervals;
}

export function weeklyReport(workspace, userId, now) {
  const from = now - 7 * DAY;
  const intervals = workIntervals(from, now, workspace.timeZone);
  const totals = {
    waitingOnOthersSeconds: 0, othersWaitedOnYouSeconds: 0,
    sentAckSeconds: null, receivedAckSeconds: null, sentAckCount: 0, receivedAckCount: 0,
  };
  const sources = [];
  for (const blocker of workspace.blockers.toReversed()) {
    const sent = blocker.requesterId === userId;
    if (!sent && blocker.recipientId !== userId) continue;
    const end = Math.min(now, blocker.resolvedAt ?? now);
    const ack = blocker.acknowledgedAt;
    const ackSeconds = ack !== null && ack >= from && ack <= now
      ? Math.max(0, ack - blocker.createdAt) / 1000 : null;
    if ((end <= from || blocker.createdAt > now) && ackSeconds === null) continue;
    const waitingSeconds = intervals.reduce((sum, [start, limit]) =>
      sum + Math.max(0, Math.min(end, limit) - Math.max(blocker.createdAt, start)) / 1000, 0);
    totals[sent ? 'waitingOnOthersSeconds' : 'othersWaitedOnYouSeconds'] += waitingSeconds;
    if (ackSeconds !== null) {
      const secondsKey = sent ? 'sentAckSeconds' : 'receivedAckSeconds';
      totals[secondsKey] = (totals[secondsKey] ?? 0) + ackSeconds;
      totals[sent ? 'sentAckCount' : 'receivedAckCount']++;
    }
    sources.push({ blocker, ackSeconds, waitingSeconds });
  }
  return { from, through: now, timeZone: workspace.timeZone, totals, sources };
}
