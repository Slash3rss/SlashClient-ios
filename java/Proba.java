import java.util.stream.IntStream;

/** The first program in Java on the iPhone: says which Java it is and whether it compiles its code or only interprets it. */
public class Proba {
	public static String run() throws Exception {
		long best = Long.MAX_VALUE;
		int sum = 0;
		for (int round = 0; round < 300; round++) {
			long start = System.nanoTime();
			sum += work();
			best = Math.min(best, System.nanoTime() - start);
		}
		// what the game leans on: threads, a lot of garbage, and lambdas
		long made = IntStream.range(0, 200_000).parallel().mapToObj(i -> "SlashClient " + i).filter(s -> s.endsWith("7")).count();
		Thread.ofVirtual().start(() -> {}).join();
		if (made != 20_000 || sum == 0) throw new IllegalStateException("wrong answer: " + made);
		return "Java %s, %.2f ms".formatted(System.getProperty("java.version"), best / 1e6);
	}

	private static int work() {
		int x = 1;
		for (int i = 0; i < 1_000_000; i++) x = x * 31 + (x >>> 7) + i;
		return x | 1;
	}
}
