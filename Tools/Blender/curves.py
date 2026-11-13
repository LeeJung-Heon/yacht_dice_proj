"""Swift SnakesCurve와 같은 centripetal Catmull–Rom 곡선이다."""
import math


def point(points, progress):
    p = max(0, min(1, progress)) * (len(points) - 1)
    i = min(len(points) - 2, int(p))
    u = p - i
    b, c = points[i:i+2]
    a = [2*x-y for x,y in zip(b,c)] if i == 0 else points[i-1]
    d = [2*x-y for x,y in zip(c,b)] if i+2 == len(points) else points[i+2]
    def dt(x,y):
        return max(0.0001, sum((v-w)**2 for v,w in zip(x,y))**0.25)
    dt0, dt1, dt2 = dt(b,a), dt(c,b), dt(d,c)
    m1 = [((b[k]-a[k])/dt0-(c[k]-a[k])/(dt0+dt1)+(c[k]-b[k])/dt1)*dt1 for k in range(3)]
    m2 = [((c[k]-b[k])/dt1-(d[k]-b[k])/(dt1+dt2)+(d[k]-c[k])/dt2)*dt1 for k in range(3)]
    return [b[k]*(2*u**3-3*u*u+1)+m1[k]*(u**3-2*u*u+u)+c[k]*(-2*u**3+3*u*u)+m2[k]*(u**3-u*u) for k in range(3)]
