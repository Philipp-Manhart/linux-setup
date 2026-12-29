.PHONY: test

test:
	bash tests/run.sh
	bash tests/profiles.sh
	bash tests/t3.sh
	bash tests/security.sh
	/usr/bin/python3 -B -m unittest discover -s tests -p 'test_*.py'
