from distutils.core import setup
from Cython.Build import cythonize

setup(name='pyboardweb',
     ext_modules=cythonize('app.py'))